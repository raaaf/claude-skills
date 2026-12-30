# audit/bin commands

Test commands: the last section below. Full `audit/bin` reference: `audit/CLAUDE.md`.

| Command | Purpose |
|---|---|
| `bash audit/bin/classify-diff.sh [--paths]` | Emit `DIFF_CLASS=prose\|code` for the current diff. Drives `/audit`'s prose gate and `/ship`'s marker-delta check; fails open to `code` |
| `bash audit/bin/test-lock.sh [--cached] <cmd...>` \| `--cmd "<string>"` | Serialize test runs across parallel fix agents/verifiers (mkdir spinlock under `--git-common-dir`; 15min TTL; a linked worktree with `test-isolation: worktree` in `.claude/ship.md` locks on its own git dir, `test-isolation: process` (every run has its own DB) takes no repo lock except for a simulator destination, `TEST_LOCK_KEY=common` forces the shared one). `--cached` = full suite: admitted as a `suite` (`xcode` when it calls xcodebuild) run, stall-watched with one restart, and a green flake-free run on an identical tree is reused for 30 min (`TEST_CACHE_HIT <key>`, shared by `/audit`, `/ship`, `deploy <app> test`). A direct unfiltered full run is cached without `--cached` (`tr_is_full_run`; a piped one is admitted as `suite` but never cached). The output stays in `<state>/test-logs` (24 h, about 50) and the last stderr line is `full output: <path>`. Used by `/audit`, `/delegate`, `/ship` and the `deploy <app> test` gate (`~/.local/bin/deploy`) |
| `bash audit/bin/affected-tests.sh <root> <base_ref> <test_command>` | `/audit` Phase 4's test selection: prints `AFFECTED=run` + `AFFECTED_CMD` (changed tests plus tests named after changed sources), `none`, or `full` (fallback: unsupported runner, config/lockfile/test-helper/migration change, >25 files). The full suite runs only in `/ship` and `deploy <app> test` |
| `bash audit/bin/test-gate.sh slot-acquire <app> \| slot-release <pid> \| run <test-cmd> <file-cmd>` | Helper of `deploy <app> test`: `slot-acquire`/`slot-release` are thin wrappers over `lib-testrun.sh` admission (two suites at once, a third waits up to 900 s; the old single `full-suite.slot` is gone); `run` reruns red browser files once, logging flakes to `~/.local/state/claude/test-flakes.jsonl`. Detail: `audit/CLAUDE.md` |
| `. audit/bin/lib-testrun.sh` | Test-run infrastructure (`tr_` functions, bash 3.2): ticket store in `~/.local/state/claude/runs`, admission (xcode ceiling 2, suite ceiling 2, global 3, memory-pressure rule, staggered), stall watchdog with one restart, process-tree kill, result cache, test-DB registry, `tr_worktree_cleanup <toplevel>`. Events: `test-events.jsonl` plus `TESTRUN <event>` lines on stderr. `TESTRUN_DISABLE=1` restores the pre-lib behaviour. Detail: `audit/CLAUDE.md` |
| `bash audit/bin/worktree-setup.sh <worktree> <main>` \| `bash audit/bin/worktree-cleanup.sh <worktree>` | Shared worktree lifecycle: setup (.env, cloned or installed vendor/node_modules, public/build; no-op for Swift repos) before work, cleanup (process groups of its test runs, registered test DBs, worktree, branch; refuses on uncommitted or unpushed work) after. Used by `/worktree` and the Feierabend daemon. Detail: `audit/CLAUDE.md` |
| `bash audit/bin/test-status.sh [--cached SECONDS \| --reap [--scope DIR]]` | Lists running test runs (project, class, state, age, progress age); `--cached` serves `<state>/test-status.cache` while it is younger than SECONDS, one caller refreshes it (for pollers); `--reap` kills process groups whose wrapper died and aged `playwright run-server` orphans inside the scope. Install: `ln -s <skills>/audit/bin/test-status.sh ~/.local/bin/test-status` |
| `. audit/bin/lib-orchestrator.sh` | Orchestrator prologue every skill sources; values cross Bash blocks only via `orch_state_save`/`orch_state_load`. bash 3.2 |
| `bash audit/bin/check-fresh-shell.sh [root]` | Finds Bash blocks calling `orch_*` without sourcing the lib, or reading an unset state variable. Detail: `audit/CLAUDE.md` |
| `bash audit/bin/check-docs-claims.sh [root]` | Mechanical doc-drift check: CLAUDE.md/README.md/`*/SKILL.md` claims verified against disk |
| `bash audit/bin/run-log.sh --start --skill <name>` \| `... --outcome <str> [...]` | Appends one terminal-outcome JSON line to `$HOME/.local/state/claude/skill-runs.jsonl`. Used by `/audit`, `/plan-it`, `/delegate`, `/ship` |

## Tests and tooling commands

Every test is a single script; there is no wrapper that runs all of them.

| Command | Purpose |
|---|---|
| `bash audit/bin/test-lock.test.sh` | Pins `test-lock.sh` (lock keys, run classes, the `--cached` result cache) |
| `bash audit/bin/lib-testrun.test.sh` | Pins `lib-testrun.sh` (admission, watchdog, cache, test-DB cleanup, worker budget, orphan kill). Timing-sensitive cases print `SKIP` when the load stays above 4 x cores for 120 s; the summary line counts them |
| `bash audit/bin/worktree-setup.sh <worktree> <main-checkout>` | Makes a fresh worktree testable (.env, vendor, node_modules, public/build), idempotent; prints `worktree-setup: FAILED <step>` and exits 1 on failure. Called by `/worktree new` and the Feierabend daemon. A symlinked `vendor` breaks Pest ("facade root not set"), never use one. Behaviour per ecosystem: script header |
| `bash audit/bin/worktree-setup.test.sh` | Pins `worktree-setup.sh` with fake composer/npm/bun/pnpm |
| `bash audit/bin/worktree-cleanup.sh <worktree>` | Ends a worktree: refuses (exit 1, one line) for the main checkout, uncommitted changes or commits no remote has; kills only processes proven to belong to it (by group, never by name), drops its registered test DBs, removes worktree and branch |
| `bash audit/bin/pre-checks.test.sh` | Pins the secret scan of `pre-checks.sh`: every pattern reported with file, line and name behind the one-grep prefilter |
| `bash audit/bin/worktree-cleanup.test.sh` | Pins the refusals, the group kill, the registry-only DB drop, the removal of worktree and branch |
| `bash audit/bin/audit-skip-tests.test.sh` | Pins the test block of SKILL.md Phase 4: the `AUDIT_SKIP_TESTS=1` guard (the Feierabend daemon runs the suite itself) and the `affected-tests.sh` dispatch |
| `bash audit/bin/check-outdated.test.sh` | Pins how `check-outdated.sh` reads audit verdicts and failed checks, with fake `npm`, `composer` and `pip-audit` |
| `bash audit/bin/affected-tests.test.sh` | Pins `affected-tests.sh` (test selection per runner, fallback to the full suite) |
| `bash audit/bin/lib-testrun-zsh.test.sh` | Pins that the lib's list loops (DB cleanup, kill tree, cache-ignore globs) split the same when sourced from zsh |
| `bash audit/bin/test-status.test.sh` | Pins `test-status.sh` (listing, scoped reaping, symlink invocation, `--cached`) |
| `bash audit/bin/oracle-lock.sh snapshot\|check\|clear --run <id> [files...]` | Content-hash lock for `/delegate`'s oracle tests plus shared test setup; state under `--git-common-dir`; `check` prints `ORACLE_CHANGED=<file>` and `ORACLE_RESULT=OK\|CHANGED\|NONE` |
| `bash audit/bin/oracle-lock.test.sh` | Pins `oracle-lock.sh` |
| `bash audit/bin/mutate.sh <root> <base-ref> [--oracle-files "<f>..."]` | Targeted mutation run for `/delegate` Phase 5: changed files matching the project's `.claude/mutation-targets`, Pest (`--mutate --covered-only`; `--class=<FQCN>`, `--path=<file>` for an enum, since `--class` matches only classes and traits) or Infection, one total budget `MUTATE_BUDGET` (600 s) inside `test-lock.sh` (common-dir lock key and `DB_DATABASE=<base>_mut`), survivors on changed lines +-3, max 15. Target line `<glob> :: TestA|TestB` pins the test classes (indirectly tested classes); Infection runs only the selected tests via `--test-framework-options=--filter`. Emits `MUTATE_RESULT=OK\|SKIP\|TIMEOUT\|ERROR`; SKIP `all-mutants-skipped` when every Infection mutant exceeded the per-mutant timeout (`MUTATE_INFECTION_TIMEOUT`, default 120 s, plus `MUTATE_NOTE=skipped-mutants:<file>:<n>`); ERROR reasons `runner-failed` and `initial-tests-failed` (Infection refuses a red suite, `MUTATE_ERROR` names the failing test file); SKIPs without `timeout`/`gtimeout`, coverage driver or runner. Infection is a manual one-time install: `curl -L -o ~/.local/share/claude/infection.phar https://github.com/infection/infection/releases/latest/download/infection.phar` (verified 2026-10-08 on zeit; `INFECTION_PHAR` overrides the path) |
| `bash audit/bin/mutate.sh <root> <base-ref> [--oracle-files "<f>..."] --files "<f>..."` | Pin mode for `/delegate`: measures exactly those files regardless of the diff, also without a `.claude/mutation-targets` file; entries may be `./relative` or absolute. Non-target files get `MUTATE_NOTE=not-a-target:<file>` only when they produced a result. Survivors on every line (cap 15 still applies) |
| `bash audit/bin/mutate.test.sh` | Pins `mutate.sh`; the Pest (plain and laravel/pao json) and Infection parsers run against real logs in `audit/bin/fixtures/mutate/` |
| `bash audit/bin/test-gate.test.sh` | Pins `test-gate.sh` (suite admission, flake rerun rules) |
| `bash audit/bin/orch-review-worktree.test.sh` | Pins the review worktree: committed, uncommitted and untracked scope files appear as an uncommitted diff at `BASE_REF`, the user's tree is untouched, remove leaves no entry |
| `bash audit/bin/orch-sensitive-paths.test.sh` | Pins `orch_sensitive_paths` (one hit per surface class; tests, style, prose files and `author` ignored) |
| `bash audit/bin/orch-zsh-source.test.sh` | Pins that the lib resolves its own directory when sourced from zsh |
| `bash audit/bin/orch-usage-report.test.sh` | Pins `orch_usage_report` (timeout, week-sum cache, a slow window sum never delays the report) |
| `bash audit/bin/orch-tree-hash.test.sh` | Pins `tree-hash.sh` (via `orch_tree_hash`): untracked non-ignored files count, ignored ones do not, the real index stays untouched, the hash equals HEAD's tree after `git add -A` and commit |
| `bash audit/bin/unaudited-base.test.sh` | Pins the quick-fix collection (`orch_unaudited_*`) |
| `bash audit/bin/check-silencing.test.sh` | Pins `check-silencing.sh` |
| `bash audit/bin/check-i18n-keys.test.sh` | Pins `check-i18n-keys.sh` (PHP key gaps with absolute and relative root, aborted php is never OK, Android default from the main source set) |
| `bash audit/bin/classify-diff.test.sh` | Pins the prose/code classification of path lists |
| `bash audit/bin/orch-ship-grant.test.sh` | Pins `orch_ship_grant`, `orch_deploy_approve` and `orch_deploy_approved` |
| `bash audit/bin/orch-tidy-branches.test.sh` | Pins `orch_tidy_branches` (which local branches the tidy phase may delete; read-only) |
| `bash audit/bin/sim-budget.test.sh` | Pins the simulator and swap budget of `lib-testrun.sh` and the direct-run routing of `test-lock.sh` |
