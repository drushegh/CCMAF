# Migrating a v1 project to CCMAF v2

CCMAF v2 moves the framework out of your repo and into Claude Code plugins.
After migrating, your project keeps only its own state (board, decisions,
contracts, settings, skills); the machinery — hooks, commands, doctor, the
update system — lives in the `ccmaf` plugins and updates via
`claude plugin update`. Your board history, decisions, and project code are
not touched by the migration. The only files of yours it edits are
`.claude/settings.json` (and `.claude/settings.local.json`, if present) —
retired hook registrations and permission entries removed, status line
retargeted; `.claude/.framework-version` (the v2 line); and `CLAUDE.md` — its
`@CLAUDE.framework.md` import is commented out, since that file is retired.
Your status line script, if you have one, moves from
`.claude/hooks/statusline.sh` to `.claude/statusline.sh`.
It is all delivered as **one revertible git commit**.

v1 is retired and gets no new features or fixes, so upgrade when you next open the project.

## The short version

> Install the plugins, restart, and run `/ccmaf:migrate`.

Everything below is what that command does, for the record.

## Step by step

1. **Start from any v1 version.** No v1 update is needed first.
2. **Install the plugin floor — once per machine, not per project:**

   ```bash
   claude plugin marketplace add drushegh/CCMAF
   claude plugin install ccmaf-kernel@ccmaf --scope user   # the safety floor — required
   claude plugin install ccmaf@ccmaf --scope user          # the core — required
   # optional siblings — user-scope, inert until used; take the lot or delete any line
   claude plugin install devhooks@ccmaf --scope user       # format/lint/test-QoL hooks v1 always ran (recommended)
   claude plugin install advisors@ccmaf --scope user       # cross-model advisor workbench (needs the codex CLI)
   claude plugin install council@ccmaf --scope user        # /council five-advisor deliberations
   claude plugin install media@ccmaf --scope user          # /image generation (needs the codex CLI)
   claude plugin install console@ccmaf --scope user        # bridge to the ccmaf-console dashboard (if Console-opted-in)
   ```

   Restart the session after installing — close and reopen your IDE or
   terminal (plugins only load at session start). The migration script
   refuses to run until both are verified — the bundled dangerous-command
   guard is never deleted before its plugin replacement is active.
3. **Run the migration** with `/ccmaf:migrate`, or by hand from a clone of this repo:

   ```bash
   bash CCMAF/plugins/ccmaf/update/migrate-v2.sh --project your-project --yes    # --dry-run to preview
   ```

   What it does, in order: rewrites `.claude/settings.json` (removes the
   retired hook registrations, keeps everything of yours, retargets the
   status line) → moves `statusline.sh` to `.claude/statusline.sh` → deletes
   the bundled framework copies, recording each in
   `.claude/.migrate-v2-tombstone` → writes `FRAMEWORK_LINE=v2` → commits.
4. **Close and reopen your IDE or terminal**, then run `/ccmaf:update`. It brings the
   project files up to the current revision and, for each missing piece (the short
   command names such as `/build`, the docs folders and so on), asks whether to restore
   it or record it as deliberately removed. Answer *restore* for anything you want.
5. **Skipped the optional lines in step 2?** The migration output re-prints
   the same sibling block, flagging the ones this project was detected using
   (e.g. `console` if you were Console-opted-in). Paste it in any terminal,
   any time; restart once afterwards to load them.

## Good to know

- **Revert:** the whole migration is one commit — `git revert <sha>` returns
  the project to v1 (the DONE banner prints the sha).
- **Customised framework files** (an edited hook, a tweaked command) are
  deleted with the rest but remain in git history:
  `git show '<migration-sha>^:<path>'` recovers any of them. Re-home custom
  work under your own filenames afterwards.
- **During the migration session** Bash calls may be denied after the old
  guard file is deleted — the stale hook registration fails closed. That is
  expected; restart rather than "fixing" it.
- **Interrupted?** Check `git status` first — don't wait for a warning. The
  bundled doctor that detects a half-migrated tree is one of the files the
  migration deletes, so once deletions have started nothing flags it for you.
  - Run `/ccmaf:migrate` again: it resumes an interrupted run, or finishes one that
    stopped just before its commit.
  - To abandon a half-run migration instead, restore the pre-migration tree
    (`git restore --source=HEAD --staged --worktree -- .`, after saving any
    edits you want to keep and removing `.claude/.migrate-v2-tombstone` if it
    was never committed), then run it again.
- **Do not use the old v1 updater to get to v2.** `apply-update.sh` only knows v1. Use
  `/ccmaf:migrate`.
