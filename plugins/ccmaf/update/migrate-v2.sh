#!/usr/bin/env bash
# migrate-v2.sh — one-shot v1 → v2 consumer crossover (TASK-166).
#
# CCMAF v2 ships as plugins from the `ccmaf` marketplace (kernel = safety
# floor, ccmaf = core, plus capability siblings). This script retires the
# bundled v1 copies from a consumer project and flips it to the v2 line.
# Design: docs/tiering/DESIGN.md "The migration bridge" (two-release
# ladder) + CORE-DESIGN.md §1/§7 in the framework dev repo.
# Reviewed 2026-08-21 (fable + sol panel — _advisors/migrate-bridge-review).
#
# What it does, in order (each step gated on the previous):
#   0. Preflight — refuse on: framework dev repo, not a git repo, dirty
#      working tree (git IS the undo mechanism; tombstone present = resume),
#      missing/unsafe retired-paths.txt. Already-v2 → no-op, or FINALIZE an
#      interrupted run (v2 line written but update/ still present or
#      uncommitted).
#   1. --dry-run exits here with the full plan (no plugin floor needed —
#      this is the "show the plan" path for people DECIDING to migrate).
#   2. Plugin gate — verify ccmaf-kernel AND ccmaf are installed+enabled
#      via `claude plugin list --json`. FAIL-SAFE: no verified kernel →
#      nothing is deleted (the bundled guard stays). Prints usage-detected
#      sibling suggestions.
#   3. Confirm (tty-guarded), then create the tombstone header FIRST —
#      every later crash window lands in the resume path.
#   4. settings.json + settings.local.json rewrite — strip hook
#      registrations + permission entries referencing retired paths
#      (path-boundary matching, not raw substrings), retarget statusLine,
#      atomic replace. Checked in full before step 3 changes anything.
#   5. Tombstone every retired path (present or not), move statusline to
#      .claude/statusline.sh, comment out CLAUDE.md's dangling
#      @CLAUDE.framework.md import, delete retired paths — update/ (this
#      script's own dir) deliberately deferred.
#   6. Write the v2 line (FRAMEWORK_LINE=v2 + SCAFFOLD_REV=1) — atomic
#      rewrite, existing fields preserved, duplicate keys upserted.
#   7. Delete .claude/framework/update/ (self-delete, the final destructive
#      act) and commit the whole migration as ONE revertible commit.
#
# After it finishes: RESTART the session, then run /ccmaf:update once — it
# brings the project files to the current revision and offers the aliases.
#
# Plugin copy: runs from the ccmaf plugin against ANY v1 project, whatever its
# pin. The project needs no v1 update first and no v1 files upstream.
#
# Flags: --project DIR (default: current folder) ·
# --dry-run (print the full plan, change nothing) · --yes (skip the
# confirmation prompt; REQUIRED when stdin is not a tty) · --no-commit
# (stage the migration, let the human make the commit).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RETIRED_LIST="$SCRIPT_DIR/retired-paths.txt"

say()  { echo "migrate-v2: $*"; }
fail() { echo "migrate-v2: ERROR — $1" >&2; exit "${2:-2}"; }

DRY=0; YES=0; NO_COMMIT=0; PROJECT_ROOT="$PWD"
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)   DRY=1 ;;
    --yes)       YES=1 ;;
    --no-commit) NO_COMMIT=1 ;;
    --project)   [ $# -ge 2 ] || fail "--project needs a folder"; PROJECT_ROOT="$2"; shift ;;
    *) fail "unknown flag '$1' (known: --project DIR --dry-run --yes --no-commit)" ;;
  esac
  shift
done
PROJECT_ROOT="$(cd "$PROJECT_ROOT" 2>/dev/null && pwd)" || fail "project folder not found"
TOMBSTONE="$PROJECT_ROOT/.claude/.migrate-v2-tombstone"
FRAMEWORK_VERSION_FILE="$PROJECT_ROOT/.claude/.framework-version"
[ -f "$FRAMEWORK_VERSION_FILE" ] \
  || fail "$PROJECT_ROOT has no .claude/.framework-version — not a CCMAF v1 project. For a new project run /ccmaf:init."

# Prose mentions of CLAUDE.framework.md (markdown links, "see CLAUDE.framework.md")
# survive the import rewrite below and point at a file this migration deletes.
# Free prose can't be rewritten safely, so list them with line numbers for a
# manual edit (audit U5). Bare-import lines and our own retirement markers are
# skipped — the rewrite handles those.
_warn_framework_md_mentions() {
  local hits
  [ -f "$PROJECT_ROOT/CLAUDE.md" ] || return 0
  hits="$(tr -d '\r' < "$PROJECT_ROOT/CLAUDE.md" | grep -n 'CLAUDE\.framework\.md' \
    | grep -v -e 'retired by migrate-v2' -e '^[0-9]*:[[:space:]]*@CLAUDE\.framework\.md[[:space:]]*$' || true)"
  [ -n "$hits" ] || return 0
  say "WARNING — CLAUDE.md still mentions CLAUDE.framework.md, which this migration deletes."
  say "  Edit these lines by hand (the always-on rules now live in the ccmaf plugin digest):"
  printf '%s\n' "$hits" | sed 's/^/    CLAUDE.md:/'
}

# python resolution with a RUN-probe — `command -v` alone accepts the
# Windows Store python.exe app-execution alias, which resolves on PATH but
# exits non-zero without running anything (the kernel guard-wrapper's
# documented class). Probe each candidate with a real execution.
PYBIN=""
for cand in python3 python py; do
  if command -v "$cand" >/dev/null 2>&1 && "$cand" -c 'import sys' >/dev/null 2>&1; then
    PYBIN="$cand"; break
  fi
done
[ -n "$PYBIN" ] || fail "no working python interpreter found (python3/python/py all absent or stubs) — needed for the settings.json rewrite. Install Python, then re-run."

_has_v2_line() {
  [ -f "$FRAMEWORK_VERSION_FILE" ] \
    && grep -Eq '^[[:space:]]*FRAMEWORK_LINE=v2[[:space:]]*$' "$FRAMEWORK_VERSION_FILE"
}

_tombstone_add() {
  if [ ! -f "$TOMBSTONE" ]; then
    {
      echo "# CCMAF v2 migration tombstone — paths retired by migrate-v2.sh."
      echo "# Existence of this file = the migration has BEGUN; it is the"
      echo "# migration marker the v2 updater's drop-refusal gate requires."
      echo "# The v2 updater never resurrects or re-prunes a path listed here."
      echo "# Grammar = framework-manifest.txt (trailing slash = directory)."
    } > "$TOMBSTONE"
  fi
  grep -qxF "$1" "$TOMBSTONE" 2>/dev/null || echo "$1" >> "$TOMBSTONE"
}

# Optional sibling plugins — ONE paste-able block, never auto-installed.
# Ids MUST match marketplace.json plugin names: siblings are UNPREFIXED
# (only ccmaf / ccmaf-kernel carry the prefix) — FS-005. Installs are
# user-scope (machine-level) and inert until used, so pasting the whole
# block is safe; the notes flag what THIS project was detected using.
print_sibling_block() {
  local adv_note="fable/sol/terra/luna advisor workbench (needs the codex CLI)"
  local con_note="bridge to the ccmaf-console web dashboard (npm server, project opt-in)"
  if [ -f "$PROJECT_ROOT/.claude/advisors.toml" ]; then
    adv_note="DETECTED IN USE: this project has an advisor registry (.claude/advisors.toml)"
  fi
  if [ -f "$PROJECT_ROOT/.claude/.console-version" ] || [ -f "$PROJECT_ROOT/.claude/.console-enabled" ]; then
    con_note="DETECTED IN USE: this project is Console-opted-in; tools/console.mjs is being retired"
  fi
  echo ""
  say "optional sibling plugins — paste the whole block in any terminal (user-scope; unused ones stay inert):"
  echo "    claude plugin install devhooks@ccmaf --scope user   # format/lint/test-QoL hooks v1 always ran (recommended)"
  echo "    claude plugin install advisors@ccmaf --scope user   # $adv_note"
  echo "    claude plugin install council@ccmaf --scope user    # /council five-advisor deliberations"
  echo "    claude plugin install media@ccmaf --scope user      # /image generation (needs the codex CLI)"
  echo "    claude plugin install console@ccmaf --scope user    # $con_note"
  echo ""
}

# --- Step 0: preflight ------------------------------------------------
[ -d "$PROJECT_ROOT/00_framework" ] \
  && fail "this project uses the original 00_framework/ layout, which this script does not know. Nothing was changed. See \"Very old projects\" in https://github.com/drushegh/CCMAF/blob/main/MIGRATING.md"

[ -f "$PROJECT_ROOT/.claude/.framework-dev-repo" ] \
  && fail "this is the framework's own dev repo — it never migrates (it IS the upstream)."

git -C "$PROJECT_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
  || fail "not a git repository. The migration's undo mechanism is git — init/commit the project first."
git -C "$PROJECT_ROOT" rev-parse --verify -q HEAD >/dev/null 2>&1 \
  || fail "repository has no commits yet — make an initial commit first (git is the undo mechanism)."

# Hardened dirty check: a git-status FAILURE must refuse, never read as clean.
status_out="$(git -C "$PROJECT_ROOT" status --porcelain)" \
  || fail "git status failed — refusing to run destructive work without a working undo mechanism."

# Unfinished = the old updater folder is still there, or the tombstone never reached a
# commit. A dirty tree alone proves nothing: the user may simply have edited since.
_unfinished() {
  [ -f "$TOMBSTONE" ] || return 1
  [ -d "$PROJECT_ROOT/.claude/framework/update" ] && return 0
  git -C "$PROJECT_ROOT" check-ignore -q -- .claude/.migrate-v2-tombstone 2>/dev/null && return 1
  ! git -C "$PROJECT_ROOT" cat-file -e "HEAD:./.claude/.migrate-v2-tombstone" 2>/dev/null
}
if _has_v2_line; then
  if _unfinished; then
    if [ "$DRY" = 1 ]; then
      say "DRY RUN — an interrupted migration would be FINALIZED (delete update/, commit). No changes made."
      exit 0
    fi
    say "FINALIZE: v2 line present but the migration did not finish (update/ still on disk and/or uncommitted changes)."
    say "  (only migration paths are committed; any unrelated uncommitted edits are left in the working tree)"
    FINALIZE=1
  else
    say "already on the v2 line (FRAMEWORK_LINE=v2 present) — nothing to migrate."
    exit 0
  fi
else
  FINALIZE=0
fi

# (Checked AFTER the already-v2 branch, and not at all in FINALIZE mode —
# a completed/finalizing migration has legitimately deleted the list.)
if [ "$FINALIZE" = 0 ]; then
  [ -f "$RETIRED_LIST" ] || fail "retired-paths.txt not found beside this script — reinstall the ccmaf plugin."
fi

if [ -n "$status_out" ] && [ "$FINALIZE" = 0 ]; then
  if [ -f "$TOMBSTONE" ]; then
    # Tombstone + dirty tree = an interrupted earlier run. Resuming IS the
    # fix — every step is idempotent and the final commit sweeps the whole
    # migration into one revert unit. Unrelated edits made since the
    # interruption are NOT swept in: Step 7 stages only migration paths.
    say "RESUME: tombstone found with a dirty tree — continuing the interrupted migration."
    say "  (only migration paths are committed; any unrelated uncommitted edits are left in the working tree)"
    mixed="$(git -C "$PROJECT_ROOT" diff --relative --name-only HEAD -- CLAUDE.md .claude/settings.json .claude/settings.local.json .claude/.framework-version | tr '\n' ' ')"
    [ -z "$mixed" ] || say "  NOTE: these files have uncommitted changes that WILL be part of the migration commit: $mixed"
  elif [ "$DRY" = 1 ]; then
    say "note: working tree is dirty — a real run will refuse until it is clean."
  else
    fail "working tree is not clean. Commit or stash everything first — the migration must be one revertible commit."
  fi
fi

# Parse + validate the retired list. Same escape-guard arms as
# apply-update.sh's _is_unsafe_manifest_path (absolute, parent-escape,
# tilde, drive-letter, backslash, empty). The backslash arm uses the QUOTED
# form `*'\'*`, as apply-update.sh does — see the note there on why it is
# preferred over the backslash-halving-fragile unquoted `*\\*`.
_is_unsafe_path() {  # <path> → 0 (true) if unsafe
  case "$1" in
    /*|*..*|*'~'*|[A-Za-z]:*|*'\'*|'') return 0 ;;
  esac
  return 1
}
retired_dirs=(); retired_files=(); ordered_dirs=()
if [ "$FINALIZE" = 0 ]; then
  while IFS= read -r line; do
    line="${line%$'\r'}"
    # Trim surrounding whitespace so the bash and python parsers agree.
    line="${line#"${line%%[![:space:]]*}"}"; line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    if _is_unsafe_path "${line%/}"; then
      fail "retired-paths.txt entry escapes the project root: '$line'. Refusing before touching anything."
    fi
    if [[ "$line" == */ ]]; then retired_dirs+=("${line%/}"); else retired_files+=("$line"); fi
  done < "$RETIRED_LIST"
  [ ${#retired_dirs[@]} -gt 0 ] || fail "retired-paths.txt lists no directories — corrupt list?"

  # A same-named file the project's own v1 version never shipped is the user's: keep it.
  # The project's manifest says what it shipped; without one, every listed name counts.
  own_manifest="$PROJECT_ROOT/.claude/framework/update/framework-manifest.txt"
  kept_files=()
  if [ -f "$own_manifest" ]; then
    shipped=(); while IFS= read -r line; do
      line="${line%$'\r'}"; [[ -z "$line" || "$line" == \#* ]] || shipped+=("$line")
    done < "$own_manifest"
    still_retired=()
    for f in "${retired_files[@]}"; do
      # Only commands and tools have names a user might have picked too.
      case "$f" in .claude/commands/*|tools/*) hit=0 ;; *) hit=1 ;; esac
      for m in "${shipped[@]}"; do
        if [ "$m" = "$f" ] || { [[ "$m" == */ ]] && [[ "$f" == "$m"* ]]; }; then hit=1; break; fi
      done
      if [ "$hit" = 0 ] && [ -e "$PROJECT_ROOT/$f" ]; then kept_files+=("$f"); else still_retired+=("$f"); fi
    done
    retired_files=(${still_retired[@]+"${still_retired[@]}"})
    for f in ${kept_files[@]+"${kept_files[@]}"}; do
      say "keeping $f: this project's v1 version did not ship it, so it is yours."
    done
  fi

  # Never delete what git cannot bring back, and never through a link out of the project.
  root_phys="$(cd "$PROJECT_ROOT" && pwd -P)"
  outside=(); unrecoverable=()
  # The old status line is moved, not deleted, unless the project already has its own.
  old_statusline=(); [ ! -e "$PROJECT_ROOT/.claude/statusline.sh" ] || old_statusline=(".claude/hooks/statusline.sh")
  for t in "${retired_dirs[@]}" ${retired_files[@]+"${retired_files[@]}"} ${old_statusline[@]+"${old_statusline[@]}"}; do
    [ -e "$PROJECT_ROOT/$t" ] || [ -L "$PROJECT_ROOT/$t" ] || continue
    parent="$(cd "$(dirname "$PROJECT_ROOT/$t")" 2>/dev/null && pwd -P)" || parent=""
    case "$parent/" in "$root_phys"/*) ;; *) outside+=("$t"); continue ;; esac
    while IFS= read -r -d '' u; do
      case "$u" in *__pycache__/*|*.pyc) ;; *) unrecoverable+=("$u") ;; esac
    done < <(git -C "$PROJECT_ROOT" ls-files -o -z -- "$t")
    # Edited or staged but never committed. A resumed run reaches this with a dirty tree.
    # (d = leave out files already deleted: an earlier interrupted run did that.)
    while IFS= read -r -d '' u; do
      unrecoverable+=("$u")
    done < <(git -C "$PROJECT_ROOT" diff --relative --name-only --no-renames --diff-filter=d -z HEAD -- "$t")
  done
  if [ ${#outside[@]} -gt 0 ]; then
    printf '    %s\n' "${outside[@]}" >&2
    fail "the paths above are reached through a link that leaves the project. Replace the link with a real folder first. Nothing was changed."
  fi
  if [ ${#unrecoverable[@]} -gt 0 ]; then
    if [ "$DRY" = 1 ]; then
      say "note: a real run will refuse, because these files hold work git has not committed:"
      printf '    %s\n' "${unrecoverable[@]:0:20}"
    else
      printf '    %s\n' "${unrecoverable[@]:0:20}" >&2
      fail "the ${#unrecoverable[@]} file(s) above hold work git has not committed, so deleting them could not be undone. Commit or move them, then run this again. Nothing was deleted."
    fi
  fi

  # Deletion order: everything else first; .claude/framework/update (this
  # script's own directory) is REMOVED from the general pass and handled as
  # the provably-final destructive action, AFTER the v2 line is written —
  # so every crash window before it still has this script on disk to resume.
  for d in "${retired_dirs[@]}"; do
    [ "$d" = ".claude/framework/update" ] || ordered_dirs+=("$d")
  done
fi

# --- Step 1: dry run (BEFORE the plugin gate — the "show the plan" path
# must work on machines still deciding whether to install anything) ------
if [ "$DRY" = 1 ] && [ "$FINALIZE" = 0 ]; then
  say "DRY RUN — would delete:"
  for f in "${retired_files[@]}"; do [ -e "$PROJECT_ROOT/$f" ] && echo "    $f"; done
  for d in "${ordered_dirs[@]}"; do [ -e "$PROJECT_ROOT/$d" ] && echo "    $d/ (recursive)"; done
  [ -d "$PROJECT_ROOT/.claude/framework/update" ] && echo "    .claude/framework/update/ (recursive, last — self-delete)"
  [ -f "$PROJECT_ROOT/.claude/hooks/statusline.sh" ] && echo "    (move) .claude/hooks/statusline.sh → .claude/statusline.sh"
  echo "    (rewrite) .claude/settings.json (+ settings.local.json if present): strip retired hook/permission refs, retarget statusLine"
  echo "    (rewrite) .claude/.framework-version: FRAMEWORK_LINE=v2 + SCAFFOLD_REV=1"
  [ -f "$PROJECT_ROOT/CLAUDE.md" ] && grep -q "@CLAUDE.framework.md" "$PROJECT_ROOT/CLAUDE.md" 2>/dev/null \
    && echo "    (rewrite) CLAUDE.md: comment out the @CLAUDE.framework.md import"
  _warn_framework_md_mentions
  say "DRY RUN — no changes made. Plugin-floor check is skipped in dry-run; a real run requires ccmaf-kernel + ccmaf installed."
  exit 0
fi

# Rewrite one settings file. `check` does everything except the write, so a file this
# cannot handle stops the run before the first change.
_rewrite_settings() {  # <settings file> <check|write>
  KEPT_FILES="$(printf '%s\n' ${kept_files[@]+"${kept_files[@]}"})" PYTHONIOENCODING=utf-8 \
    "$PYBIN" - "$1" "$RETIRED_LIST" "$2" "$PROJECT_ROOT" <<'PYEOF'
import json, os, re, sys

settings_path, retired_path, mode, project_root = sys.argv[1:5]
name = os.path.basename(settings_path)

retired = []
with open(retired_path, encoding="utf-8") as f:
    for line in f:
        line = line.strip().rstrip("\r").strip()
        if not line or line.startswith("#"):
            continue
        retired.append(line.rstrip("/"))
kept = set(os.environ.get("KEPT_FILES", "").split())
retired = [r for r in retired if r not in kept]
retired.append(".claude/hooks/statusline.sh")  # moved, old path is dead

# Path-BOUNDARY matching, not raw substrings: the retired path must not be
# followed by a path-continuation character, so `.claude/commands/test.md`
# never matches a consumer's `.claude/commands/test.md.backup`, while a
# retired DIR still matches its children (`/` is a boundary char).
patterns = [re.compile(re.escape(r) + r"(?![A-Za-z0-9._-])") for r in retired]

def slashes(p):
    # Shell escapes (\" \$ and "\ ") go first: they are not path separators.
    return re.sub(r"""\\+(?=["'$` ])""", "", p).replace("\\", "/")


def spellings(path):
    """F:/x, /f/x, //f/x, /mnt/f/x ... all name one folder."""
    p = slashes(path).rstrip("/").lower()
    m = re.match(r"^(?:/mnt/|/cygdrive/|/)?([a-z]):?(/.*)$", p)
    if not m:
        return {p}
    d, rest = m.groups()
    return {p, d + ":" + rest, "/" + d + rest, "//" + d + rest, "/mnt/" + d + rest, "/cygdrive/" + d + rest}


roots = spellings(project_root)
home = slashes(os.path.expanduser("~"))
HOME_VAR = re.compile(r"^(?:~|\$HOME|\$\{HOME\}|\$env:USERPROFILE|\$env:HOME|%USERPROFILE%)(?=/)", re.I)


def is_ours(left):
    """Given the text before a retired path: is it the one in THIS project?

    Only a clear pointer elsewhere (home folder, another absolute or named
    folder) counts as the user's own. Anything unclear is ours: a hook left
    registered on a deleted guard blocks every shell command.
    """
    left = left.replace('"', "").replace("'", "")
    if any(left.lower().endswith(r + "/") for r in roots):
        return True
    tok = re.search(r"[^\s`(),;=|&<>]*$", left).group(0)
    tok = HOME_VAR.sub(lambda _: home, tok)
    if tok.lower().rstrip("/") in roots:
        return True
    if tok in ("", "/"):
        return True
    return not re.match(r"~|[A-Za-z]:/|/|[A-Za-z0-9_-]|\.[A-Za-z0-9_-]", tok)


outside = set()


def refs_retired(value):
    s = slashes(str(value))
    ours = False
    for p in patterns:
        for m in p.finditer(s):
            if is_ours(s[:m.start()]):
                ours = True
            else:
                outside.add(str(value))
    return ours


# utf-8-sig: Windows PowerShell 5 writes a BOM, which plain utf-8 rejects.
try:
    with open(settings_path, encoding="utf-8-sig") as f:
        data = json.load(f)
except ValueError as e:
    sys.exit(f"migrate-v2: {name} is not valid JSON in UTF-8 ({e}).")
if not isinstance(data, dict):
    sys.exit(f"migrate-v2: {name} does not hold a JSON object.")

stripped_hooks = 0
hooks = data.get("hooks")
if isinstance(hooks, dict):
    for event in list(hooks.keys()):
        groups = hooks[event]
        if not isinstance(groups, list):
            continue
        new_groups = []
        for g in groups:
            inner = g.get("hooks") if isinstance(g, dict) else None
            if isinstance(inner, list):
                kept = [h for h in inner if not (isinstance(h, dict) and refs_retired(h.get("command", "")))]
                stripped_hooks += len(inner) - len(kept)
                if kept:
                    g["hooks"] = kept
                    new_groups.append(g)
            else:
                new_groups.append(g)
        if new_groups:
            hooks[event] = new_groups
        else:
            del hooks[event]
    if not hooks:
        del data["hooks"]

stripped_perms = 0
perms = data.get("permissions")
if isinstance(perms, dict):
    for key in ("allow", "ask", "deny"):
        vals = perms.get(key)
        if isinstance(vals, list):
            kept = [v for v in vals if not refs_retired(v)]
            stripped_perms += len(vals) - len(kept)
            perms[key] = kept

# statusLine: retarget ONLY the retired path token (both separator
# spellings) — never normalise the rest of the command string.
sl = data.get("statusLine")
if isinstance(sl, dict) and isinstance(sl.get("command"), str):
    cmd = sl["command"]
    old = re.compile(r"\.claude[/\\]hooks[/\\]statusline\.sh(?![A-Za-z0-9._-])")
    cmd = old.sub(lambda m: ".claude/statusline.sh" if is_ours(slashes(cmd[:m.start()])) else m.group(0), cmd)
    sl["command"] = cmd

out = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
json.loads(out)  # validate the exact bytes we are about to persist
if mode == "check":
    sys.exit(0)
tmp = settings_path + ".migrate-tmp"
with open(tmp, "w", encoding="utf-8", newline="\n") as f:
    f.write(out)
os.replace(tmp, settings_path)  # atomic — no truncate-then-die window
print(f"migrate-v2:   {name} — stripped {stripped_hooks} hook registration(s), "
      f"{stripped_perms} permission entry/entries; statusLine retargeted where present.")
if outside:
    print(f"migrate-v2:   {name} — kept these, which point outside this project:")
    for v in sorted(outside):
        print("    " + v[:200])
PYEOF
}

# --- Step 2: plugin gate (FAIL-SAFE — guard is never orphaned) --------
if [ "$FINALIZE" = 0 ]; then
  say "checking the plugin floor (ccmaf-kernel + ccmaf) ..."
  # Asked from inside the project: a project can disable a plugin for itself.
  plugin_json=""
  if command -v claude >/dev/null 2>&1; then
    if command -v timeout >/dev/null 2>&1; then
      plugin_json="$(cd "$PROJECT_ROOT" && timeout 20 claude plugin list --json 2>/dev/null || true)"
    else
      plugin_json="$(cd "$PROJECT_ROOT" && claude plugin list --json 2>/dev/null || true)"
    fi
  fi

  _plugin_active() {  # <name> → 0 if installed AND enabled per the probe output
    [ -n "$plugin_json" ] || return 1
    # JSON travels via env, not stdin — `python -` already consumes stdin
    # for the program text. Pessimistic on shape: enabled must be literal
    # true; malformed entries are ignored, not trusted.
    PLUGIN_JSON="$plugin_json" "$PYBIN" - "$1" <<'PYEOF'
import json, os, sys
name = sys.argv[1]
try:
    plugins = json.loads(os.environ.get("PLUGIN_JSON", ""))
except Exception:
    sys.exit(1)
if isinstance(plugins, dict):  # tolerate {"plugins": [...]} wrappers
    plugins = plugins.get("plugins", [])
if not isinstance(plugins, list):
    sys.exit(1)
for p in plugins:
    if not isinstance(p, dict):
        continue
    pid = str(p.get("id", p.get("name", "")))
    if (pid == name or pid.startswith(name + "@")) and p.get("enabled") is True:
        sys.exit(0)
sys.exit(1)
PYEOF
  }

  missing=()
  _plugin_active "ccmaf-kernel" || missing+=("ccmaf-kernel")
  _plugin_active "ccmaf"        || missing+=("ccmaf")
  if [ ${#missing[@]} -gt 0 ]; then
    echo "migrate-v2: REFUSING — cannot verify these plugins are installed + enabled: ${missing[*]}" >&2
    echo "" >&2
    echo "  The migration deletes the bundled dangerous-command guard and every bundled" >&2
    echo "  command/hook; their plugin replacements MUST be active first (fail-safe)." >&2
    echo "  (If they ARE installed, the probe itself failed — check that the \`claude\`" >&2
    echo "  CLI runs and that \`claude plugin list --json\` works in this shell.)" >&2
    echo "" >&2
    echo "  Install them (one paste), close and reopen your IDE/terminal — that IS" >&2
    echo "  the 'restart'; plugins load at session start — then re-run this script:" >&2
    echo "    claude plugin marketplace add drushegh/CCMAF" >&2
    echo "    claude plugin install ccmaf-kernel@ccmaf --scope user   # the safety floor — required" >&2
    echo "    claude plugin install ccmaf@ccmaf --scope user          # the core — required" >&2
    echo "    # optional siblings — inert until used; take the lot now and restart ONCE" >&2
    echo "    claude plugin install devhooks@ccmaf --scope user       # format/lint/test-QoL hooks (recommended)" >&2
    echo "    claude plugin install advisors@ccmaf --scope user       # advisor workbench (needs the codex CLI)" >&2
    echo "    claude plugin install council@ccmaf --scope user        # /council deliberations" >&2
    echo "    claude plugin install media@ccmaf --scope user          # /image generation (needs the codex CLI)" >&2
    echo "    claude plugin install console@ccmaf --scope user        # ccmaf-console dashboard bridge" >&2
    exit 4
  fi
  say "plugin floor verified: ccmaf-kernel + ccmaf active."

  print_sibling_block


  for sf in "$PROJECT_ROOT/.claude/settings.json" "$PROJECT_ROOT/.claude/settings.local.json"; do
    [ -f "$sf" ] || continue
    _rewrite_settings "$sf" check \
      || fail "cannot read ${sf#"$PROJECT_ROOT"/} (reason above). Fix or re-save it, then run this again. This run changed nothing."
  done

  # Ignored/untracked content under retired dirs is OUTSIDE git's undo
  # reach — surface it before the human confirms. (Framework-owned dirs
  # were always replaced wholesale by the v1 updater, so anything here was
  # already living dangerously — but say it, don't assume it.)
  ignored_hits="$(git -C "$PROJECT_ROOT" status --ignored --porcelain -- "${ordered_dirs[@]}" ".claude/framework/update" 2>/dev/null | grep '^!!' | head -10 || true)"
  if [ -n "$ignored_hits" ]; then
    say "WARNING — git-IGNORED content exists under retired directories; deletion is NOT undoable by git revert:"
    printf '%s\n' "$ignored_hits" | sed 's/^!!/    /'
    say "  Copy anything you need out of these paths before confirming."
  fi

  # --- Step 3: confirm (tty-guarded), then arm the resume path ----------
  say "plan: tombstone → rewrite settings → move statusline → delete ${#retired_files[@]} files + $(( ${#ordered_dirs[@]} + 1 )) dirs → v2 line → self-delete update/ → one commit."
  if [ "$YES" != 1 ]; then
    if [ ! -t 0 ]; then
      fail "non-interactive session without --yes — refusing (nothing changed). Re-run with --yes." 4
    fi
    printf 'migrate-v2: proceed? Type "migrate" to continue: '
    read -r reply
    [ "$reply" = "migrate" ] || fail "aborted by user (nothing changed)." 4
  fi

  # Arm the resume path BEFORE the first mutation: a header-only tombstone
  # is harmless to the updater (comments → zero exclusions) and routes
  # every later crash window into RESUME instead of the generic refusal.
  _tombstone_add ".claude/framework/update/"

  # --- Step 4: settings rewrite (validate + atomic, BEFORE any deletion) -
  for sf in "$PROJECT_ROOT/.claude/settings.json" "$PROJECT_ROOT/.claude/settings.local.json"; do
    [ -f "$sf" ] || continue
    if ! git -C "$PROJECT_ROOT" ls-files --error-unmatch -- "$sf" >/dev/null 2>&1; then
      backup_dir="$(cd "$PROJECT_ROOT" && cd "$(git rev-parse --git-dir)" && pwd)/ccmaf-migrate-backup"
      mkdir -p "$backup_dir"
      [ -e "$backup_dir/$(basename "$sf")" ] || cp -p "$sf" "$backup_dir/"
      say "git does not track ${sf#"$PROJECT_ROOT"/}; original saved in $backup_dir"
    fi
    say "rewriting ${sf#"$PROJECT_ROOT"/} (strip retired hook/permission refs, retarget statusLine) ..."
    _rewrite_settings "$sf" write
  done
  [ -f "$PROJECT_ROOT/.claude/settings.json" ] \
    || say "no .claude/settings.json — skipping the rewrite (nothing registered the v1 hooks here)."

  # --- Step 5: statusline move, CLAUDE.md import, deletions -------------
  if [ -f "$PROJECT_ROOT/.claude/hooks/statusline.sh" ]; then
    _tombstone_add ".claude/hooks/statusline.sh"
    if [ -e "$PROJECT_ROOT/.claude/statusline.sh" ]; then
      # Consumer already owns a .claude/statusline.sh — theirs wins.
      rm -f "$PROJECT_ROOT/.claude/hooks/statusline.sh"
      say "  .claude/statusline.sh already exists (kept); retired the hook copy."
    else
      mv "$PROJECT_ROOT/.claude/hooks/statusline.sh" "$PROJECT_ROOT/.claude/statusline.sh"
      say "  moved .claude/hooks/statusline.sh → .claude/statusline.sh"
    fi
  fi

  # CLAUDE.framework.md is retired below; CLAUDE.md's @import of it would
  # dangle forever (/ccmaf:init never edits an existing CLAUDE.md).
  if [ -f "$PROJECT_ROOT/CLAUDE.md" ] && grep -q "@CLAUDE\.framework\.md" "$PROJECT_ROOT/CLAUDE.md"; then
    "$PYBIN" - "$PROJECT_ROOT/CLAUDE.md" <<'PYEOF'
import os, re, sys
p = sys.argv[1]
# surrogateescape + newline="": bytes that are not UTF-8, and CRLF, come back out unchanged.
with open(p, encoding="utf-8", errors="surrogateescape", newline="") as f:
    lines = f.read().split("\n")
# Only the import TOKEN is retired — never the rest of the line. A line that
# is nothing but the import becomes the retirement comment (as before); an
# import sharing a line with other content (e.g. "Rules: @CLAUDE.framework.md
# plus my notes") keeps that content and gets an inline marker in place of
# the token. Mentions inside a `code span` are not imports and stay as-is.
TOKEN = re.compile(r"(?<![`\w@/.])@CLAUDE\.framework\.md(?![\w`.-])")
FULL = "<!-- retired by migrate-v2: @CLAUDE.framework.md import — always-on rules now live in the ccmaf plugin digest -->"
INLINE = "<!-- retired by migrate-v2: CLAUDE.framework.md import -->"
out = []
for l in lines:
    if l.lstrip().startswith("<!--") or not TOKEN.search(l):
        out.append(l)
    elif l.strip() == "@CLAUDE.framework.md":
        out.append(FULL + ("\r" if l.endswith("\r") else ""))
    else:
        out.append(TOKEN.sub(INLINE, l))
if out == lines:
    print("migrate-v2:   CLAUDE.md — no live @CLAUDE.framework.md import (only comments/code-span mentions); left unchanged.")
    sys.exit(0)
tmp = p + ".migrate-tmp"
with open(tmp, "w", encoding="utf-8", errors="surrogateescape", newline="") as f:
    f.write("\n".join(out))
os.replace(tmp, p)
print("migrate-v2:   CLAUDE.md — commented out the @CLAUDE.framework.md import (rest of the line kept).")
PYEOF
  fi
  _warn_framework_md_mentions

  # Tombstone EVERY retired path — present or already absent — so the
  # tombstone is the canonical retirement set, then delete what exists.
  deleted=0
  for f in "${retired_files[@]}"; do
    _tombstone_add "$f"
    if [ -e "$PROJECT_ROOT/$f" ]; then
      # A file entry that exists as a directory on disk still retires.
      if [ -d "$PROJECT_ROOT/$f" ]; then rm -rf "${PROJECT_ROOT:?}/${f:?}"; else rm -f "${PROJECT_ROOT:?}/${f:?}"; fi
      deleted=$((deleted + 1))
    fi
  done
  for d in "${ordered_dirs[@]}"; do
    _tombstone_add "$d/"
    if [ -e "$PROJECT_ROOT/$d" ]; then
      rm -rf "${PROJECT_ROOT:?}/${d:?}"
      deleted=$((deleted + 1))
    fi
  done
  # Empty shells left behind once their last framework file is gone.
  rmdir "$PROJECT_ROOT/.claude/hooks/lib" "$PROJECT_ROOT/.claude/hooks" 2>/dev/null || true
  say "deleted $deleted retired path(s); tombstone records the full retirement set."

  # --- Step 6: the activation switch — the v2 line ----------------------
  # Atomic rewrite (build + rename), upserting the two keys so no duplicate
  # or partially-written state can read as migrated.
  fv_tmp="$FRAMEWORK_VERSION_FILE.migrate-tmp"
  mkdir -p "$PROJECT_ROOT/.claude"
  {
    if [ -f "$FRAMEWORK_VERSION_FILE" ]; then
      grep -Ev '^[[:space:]]*(FRAMEWORK_LINE|SCAFFOLD_REV)=' "$FRAMEWORK_VERSION_FILE" || true
    else
      echo "# CCMAF framework version (v2 line — written by migrate-v2.sh)"
    fi
    echo ""
    echo "# --- v2 line (written by migrate-v2.sh $(date -u +%Y-%m-%dT%H:%M:%SZ)) ---"
    echo "FRAMEWORK_LINE=v2"
    echo "SCAFFOLD_REV=1"
  } > "$fv_tmp"
  mv -f "$fv_tmp" "$FRAMEWORK_VERSION_FILE"
  say "v2 line written (FRAMEWORK_LINE=v2, SCAFFOLD_REV=1)."
fi  # end of the non-FINALIZE path

# --- Step 7: self-delete update/ (final destructive act) + commit ------
if [ -d "$PROJECT_ROOT/.claude/framework/update" ]; then
  _tombstone_add ".claude/framework/update/"
  rm -rf "${PROJECT_ROOT:?}/.claude/framework/update"
  say "retired .claude/framework/update/ (this script's own directory — the final deletion)."
fi

# Stage ONLY the migration's own paths. A blanket `git add -A` swept any
# unrelated uncommitted edit (made after an interrupted run, before a
# FINALIZE/RESUME) silently into the migration commit. The migration set =
# every tombstoned path (the full retirement set, update/ included) plus
# the fixed files this script rewrites/creates. Everything else that is
# dirty is unstaged again and reported, never committed.
_migration_prefixes=(
  ".claude/.migrate-v2-tombstone"
  ".claude/.framework-version"
  ".claude/settings.json"
  ".claude/settings.local.json"
  ".claude/statusline.sh"
  ".claude/hooks/statusline.sh"
  "CLAUDE.md"
)
if [ -f "$TOMBSTONE" ]; then
  while IFS= read -r line; do
    line="${line%$'\r'}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    _is_unsafe_path "${line%/}" && continue
    _migration_prefixes+=("${line%/}")
  done < "$TOMBSTONE"
fi
_is_migration_path() {  # <repo-root-relative path> → 0 if the migration owns it
  local rel="$1" m
  for m in "${_migration_prefixes[@]}"; do
    [ "$rel" = "$m" ] && return 0
    case "$rel" in "$m"/*) return 0 ;; esac
  done
  return 1
}
git -C "$PROJECT_ROOT" add -A -- .
# Repo-wide, not just this folder: the project may be a subfolder of a bigger repo, and
# `git commit` takes the whole index.
repo_top="$(git -C "$PROJECT_ROOT" rev-parse --show-toplevel)"
repo_prefix="$(git -C "$PROJECT_ROOT" rev-parse --show-prefix)"
unrelated=()
while IFS= read -r -d '' f; do
  case "$f" in "$repo_prefix"*) _is_migration_path "${f#"$repo_prefix"}" && continue ;; esac
  unrelated+=("$f")
done < <(git -C "$repo_top" diff --cached --name-only --no-renames -z)
if [ ${#unrelated[@]} -gt 0 ]; then
  git -C "$repo_top" reset -q -- "${unrelated[@]}" 2>/dev/null \
    || fail "could not unstage unrelated changes — commit manually; review 'git diff --cached' first." 5
fi
if git -C "$PROJECT_ROOT" diff --cached --quiet; then
  # A finalize run whose only work was deleting never-committed strays can
  # end on an already-clean tree — success, nothing left to commit.
  say "tree is clean — nothing left to commit."
elif [ "$NO_COMMIT" = 1 ]; then
  say "--no-commit: the full migration is STAGED — review with 'git diff --cached', then commit it as ONE commit."
else
  git -C "$PROJECT_ROOT" commit -q -m "chore: migrate to CCMAF v2 (plugins) — retire bundled v1 copies (migrate-v2.sh)" \
    || fail "git commit failed — the tree still holds the migration; commit manually as one commit." 5
  commit_sha="$(git -C "$PROJECT_ROOT" rev-parse --short HEAD)"
  say "committed as $commit_sha. Revert with: git revert $commit_sha"
fi
if [ ${#unrelated[@]} -gt 0 ]; then
  say "NOT committed — ${#unrelated[@]} unrelated uncommitted change(s) left in your working tree (not part of the migration):"
  _shown=0
  for f in "${unrelated[@]}"; do
    if [ "$_shown" -ge 20 ]; then echo "    …"; break; fi
    echo "    $f"; _shown=$((_shown + 1))
  done
fi

echo ""
say "DONE. Next steps:"
echo "  1. CLOSE AND REOPEN whatever hosts this Claude Code session — the VS Code"
echo "     window, the terminal, the app. That IS the 'restart'; nothing else is."
echo "     ⚠ Until then, further Bash calls in THIS session may be DENIED by the"
echo "     stale guard-hook registration (it points at a deleted file and fails"
echo "     closed). Expected — do NOT try to fix or revert it; just close and reopen."
echo "  2. In the new session, run /ccmaf:update once. It brings the project files"
echo "     to the current revision and offers the bare command aliases (/build, …)."
echo "  3. Optional: paste the sibling-plugin block below (any terminal, any time)."
echo "  4. Deleted v1 files (including any you had customised) remain in git"
echo "     history: git show '<commit>^:<path>' recovers any of them."
print_sibling_block
