---
description: Upgrade an old v1 CCMAF project to v2 (plugins) in one revertible commit
---
# /ccmaf:migrate: v1 project to v2

Works on any v1 project that has `.claude/.framework-version`. No v1 update is needed first.

1. **Check it applies.** `.claude/.framework-version` must exist without a
   `FRAMEWORK_LINE=v2` line. Already v2: say so and stop. No file: this is not a
   v1 project; `/ccmaf:init` sets up a new one.
   If `.claude/.framework-dev-repo` exists the script refuses. That marker belongs
   only in the framework's own repo; if this is an ordinary project that inherited
   it, tell the user and ask before removing it.
2. **Get level with the remote first:** `git pull --ff-only` when the branch has an
   upstream. Another machine may already have upgraded or updated this project, and
   upgrading an old copy creates a conflict. If the pull is refused, stop and tell the user.
3. **Preview:** `bash "${CLAUDE_PLUGIN_ROOT}/update/migrate-v2.sh" --dry-run`.
   Tell the user in a few lines what goes, and that their board, decisions, skills
   and code stay.
4. **On their go-ahead:** `bash "${CLAUDE_PLUGIN_ROOT}/update/migrate-v2.sh" --yes`.
   It needs a clean working tree and the `ccmaf-kernel` and `ccmaf` plugins enabled in
   that project. It refuses, changing nothing, if they are missing or if it would delete
   a file git cannot restore. Files with a framework name that this project's v1 version
   did not ship are kept. If the user already asked for the
   upgrade, that is the go-ahead.
5. **Fix the leftovers it lists:** lines in `CLAUDE.md` that still name
   `CLAUDE.framework.md`. Commit that separately.
6. **Restart, then `/ccmaf:update`** to bring the project files to the current
   revision. Shell commands may be blocked until the restart, because the session
   still points at the deleted v1 guard. Do not work around that.

Undo: `git revert <sha>`, using the commit the script prints. Never push unless asked.
