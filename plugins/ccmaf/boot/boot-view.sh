#!/usr/bin/env bash
set -uo pipefail
# boot-view.sh — stateless cold-start INDEX (stdout only, never a file).
#
# Prints pointers, not bodies: the newest work-in-progress note, STATUS blockers
# and next steps, the headings of open tasks, and counts for the rest. The
# SessionStart output has a hard size ceiling, and the old verbatim view (133 KB
# on a mature board) was truncated away before it reached STATUS at all. The
# model reads a task's own entry when it picks the task up.
#
# Order is by importance, because core-context.sh cuts the END off when the whole
# start-up text is too long: STATUS, newest progress note, tasks, decisions.
#
# FAIL-CLOSED: a duplicate task ID or an unclosed HTML comment in TASKS.md prints
# one line to stderr and exits 2; cold-start.sh turns that into a "read the files
# directly" line. A task heading in the wrong shape is listed as malformed, never
# dropped. Every slice is byte-capped and says so when cut.

ROOT="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
S="$ROOT/.claude"
TASKS="$S/TASKS.md"; STATUS="$S/STATUS.md"; DEC="$S/DECISIONS.md"; PROG="$S/claude-progress.txt"

fail() { printf 'BOOT VIEW INCOMPLETE (%s) — fall back to full-file reads.\n' "$1" >&2; exit 2; }

# clip <max-bytes> <where-the-rest-is> — whole lines up to the cap (a single
# over-long line is cut), then a pointer when anything was dropped.
clip() {
  LC_ALL=C awk -v max="$1" -v src="$2" '
    { sub(/\r$/, "") }
    cut { next }
    used + length($0) + 1 > max {
      room = max - used
      if (room > 80) { s = substr($0, 1, room); sub(/[ \t][^ \t]*$/, "", s); print s " …" }
      cut = 1; next
    }
    { print; used += length($0) + 1 }
    END { if (cut) print "[cut — rest in " src "]" }'
}

# uncomment <file> — the file without CRs and without HTML comment blocks (the
# templates keep example entries in them). Exits 3 when a comment never closes.
uncomment() {
  awk '
    { sub(/\r$/, "") }
    c { if (/-->/) c = 0; next }
    /^[ \t]*<!--/ { if (!/-->/) c = 1; next }
    { print }
    END { if (c) exit 3 }' "$1"
}

# section <file> <heading-regex> — body of the first matching `## ` section,
# minus blank lines and HTML comments.
section() {
  uncomment "$1" | awk -v re="$2" '
    /^## / { if (on) exit; if ($0 ~ re) on = 1; next }
    on && !/^[ \t]*$/ { print }'
}

printf '## BOOT VIEW — index only; the files in .claude/ are canonical\n'

for f in "$STATUS" "$DEC"; do
  [ -f "$f" ] && { uncomment "$f" >/dev/null || printf '\n[%s has an HTML comment that never closes, so entries after it are missing here: read the file]\n' ".claude/${f##*/}"; }
done

if [ -f "$STATUS" ]; then
  for pair in "WIP|^## .*WIP" "Blockers|^## Blockers" "Next up|^## Next"; do
    body=$(section "$STATUS" "${pair#*|}")
    case "$body" in ''|'- None'|'- None.'|'None'|'None.') continue ;; esac
    printf '\n### STATUS: %s\n' "${pair%%|*}"
    printf '%s\n' "$body" | clip 500 ".claude/STATUS.md"
  done
fi

if [ -f "$PROG" ]; then
  # The newest entry: the first WIP block or dated/session heading in the file.
  note=$(awk '
    { sub(/\r$/, "") }
    /^##+ / {
      if (on) exit
      if ($0 ~ /WIP|20[0-9][0-9]-[0-9][0-9]/) on = 1
    }
    on && !/^[ \t]*$/ { print }' "$PROG")
  [ -n "$note" ] && { printf '\n### Newest progress entry\n'; printf '%s\n' "$note" | clip 800 ".claude/claude-progress.txt"; }
fi

if [ -f "$TASKS" ]; then
  board=$(uncomment "$TASKS") || fail "an HTML comment in TASKS.md never closes"
  dupe=$(printf '%s\n' "$board" | grep -oE '^#### \[(TASK|BUG)-[0-9]+\]' | sort | uniq -d | head -n 1)
  [ -z "$dupe" ] || fail "duplicate task heading id ${dupe#\#\#\#\# }"
  # Rows: rank<TAB>section<TAB>heading, then one C row per section count. Rank
  # puts malformed, active and blocked entries ahead of the Todo queue.
  rows=$(printf '%s\n' "$board" | awk '
    /^## /  { sec = "(no section)"; next }
    /^#+ +\[?(TASK|BUG)-[0-9]/ && !/^#### \[/ {
      print "0\tMalformed headings (want `#### [TASK-N] Title`)\t" $0; next }
    /^### / { sec = substr($0, 5); next }
    /^#### \[/ {
      if (sec == "") sec = "(no section)"
      if (!(sec in n)) order[++k] = sec
      n[sec]++
      if (sec ~ /^(In Progress|Fixing|Testing)/)              print "1\t" sec "\t" substr($0, 6)
      else if (sec ~ /^Blocked/)                              print "2\t" sec "\t" substr($0, 6)
      else if (sec ~ /^(In Review|Ready for|Reported)/)       print "3\t" sec "\t" substr($0, 6)
      else if (sec ~ /^Todo/ && ++todo <= 5)                  print "4\t" sec "\t" substr($0, 6)
    }
    END { for (i = 1; i <= k; i++) print "C\t" order[i] "\t" n[order[i]] }')
  printf '\n### Tasks — %s\n' "$(printf '%s\n' "$rows" | awk -F'\t' '$1 == "C" { printf "%s%s: %s", s, $2, $3; s = " · " }')"
  for rank in 0 1 2 3 4; do
    # A cap per rank, so a long active list cannot push out the blocked one.
    case "$rank" in 1) cap=600 ;; 2|3) cap=300 ;; *) cap=250 ;; esac
    printf '%s\n' "$rows" | LC_ALL=C awk -F'\t' -v r="$rank" '
      $1 == r { if ($2 != last) { print $2 ":"; last = $2 }
                h = $3; if (length(h) > 120) { h = substr(h, 1, 120); sub(/[ \t][^ \t]*$/, "", h); h = h " …" }
                print "- " h }' | clip "$cap" ".claude/TASKS.md"
  done
fi

if [ -f "$DEC" ]; then
  titles=$(uncomment "$DEC" | grep -E '^## (2[0-9]{3}-|DEC-)' | head -n 3 | sed 's/^## /- /')
  [ -n "$titles" ] && { printf '\n### Latest decisions (titles)\n'; printf '%s\n' "$titles" | clip 350 ".claude/DECISIONS.md"; }
fi
exit 0
