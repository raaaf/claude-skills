# Why ship asks, skips and scans the way it does

## Ship grant (Phase 0)

`SHIP_GRANT` is `present` when a UserPromptSubmit hook recorded that the user typed `/ship` (or an
authorizing phrase such as "zieh durch") himself in this session within the last hour; where no such
hook is installed the value is `absent` and the deploy ask in Phase 4 stays.

## Quick-fix mode (Phase 0.5)

`skipped` is a deliberate up-front choice and is logged as such. Once the gate fired, the audit
cannot be declined; the push-guard hook guards a push without a fresh marker. `bypassed` appears
only in older ledger rows.

## Commit message argument (Phase 1)

`$ARGUMENTS`, not a named argument: a commit message is free text, and named or indexed arguments map to shell-quoted *positions*, so `/ship fix: broken login` would bind only `fix:`. `$ARGUMENTS` expands to the full argument string as typed.

## Secret check (Phase 1)

Check the staged diff for sensitive files and for secret-shaped content. The filename grep alone is
not a secret check: a token pasted into `config/services.php` has an innocent name, and the audit
marker Phase 2 accepts may be up to 1800s old, so a secret added after that audit ran would reach
the remote unscanned. `pre-checks.sh` scans file content of every
changed and staged file with the same patterns `/audit` uses and prints `file:line: pattern-name`
only, never the value.

## Deploy trust (Phase 4)

`DEPLOY_COMMAND` is read from the audited repo's own `.claude/ship.md` (same trust boundary as
`TEST_COMMAND` in Phase 2b, see CLAUDE.md Gotchas). It is repo-supplied config and the one step that
is both irreversible and production-facing, so it runs unseen only under two conditions: the user
typed `/ship` himself (`SHIP_GRANT` is `present`), and this exact command text was approved once for
this repo (sha256 stored per repo root, the same pattern as the screens trust). A changed text is a
new approval. The resolved command is always printed first.
