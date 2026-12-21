# Closing: tidy steps, failure handling, summary

## Phase 5.8: manual tidy steps

Then, each step only when it applies, never by a broad `pkill`:
- This run's own worktree (one this session created): `bash "$AUDIT_BIN/worktree-cleanup.sh" <worktree>` (`orch_resolve_audit_root` sets `AUDIT_BIN`), unless that worktree is the current directory. The script refuses on uncommitted or unpushed work (exit 1, one `refused` line) and removes the worktree and its branch itself; a refusal is a `Tidy:` entry.
- Dev servers this session started through Bash: stop only those, by their known PID or background task.
- The project's test simulator: shut it down only when a `test-status` command exists and shows no other lock; otherwise leave it running.
- In T3 Code, as the last step: settle the thread (tool `t3_thread_organize`, action `settle`).

Everything not removed (branches whose `-d` failed, remote branches kept, other worktrees, a simulator left running) goes into the Summary's `Tidy:` line, each with the command that removes it; `TIDY_LEFT` lines above are those entries. Nothing left: `Tidy: clean`.

## Phase 6: Failure Handling

If `CI_STATUS` is not `success` for a `ci` deploy: run the log call (`outcome=deploy_failed`), report the run URL, stop.

If deploy failed: run the log call (`outcome=deploy_failed`), then:
```
Deploy failed.

Command: {DEPLOY_COMMAND}
Exit code: {N}
Output: {last 20 lines}

Next step: reproduce the deploy failure locally and write a regression test before fixing it.
```

If health check failed: run the log call (`outcome=health_failed`), then:
```
Deploy succeeded but health check failed.

URL: {HEALTH_URL}
Response: {curl output}

Check: app logs, recent error monitoring, or reproduce the failure locally with a regression test.
```

The run stops here: print the project's rollback hint if `.claude/ship.md` (a `rollback:` line, read with `orch_ship_value rollback`) or the deploy tool offers one, and do not continue to any later phase (no Phase 5.5, no Phase 5.8).

## Summary Output

```
Shipped.

Docs:     {n files updated, listed / "none needed"}
Commit:   {short SHA} {message}
Audit:    {passed / passed after rerun / skipped (quick fix) / skipped, collected (N commits pending)}
Push:     origin/{branch}
Deploy:   {command or "CI/CD triggered" or "skipped by user"}
Health:   {OK / FAILED / not configured}
CI run:   {url or "n/a"}
Tidy:     {clean / what is left, each with the command to remove it}
```
