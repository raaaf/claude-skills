# /screens internals

Rules and commands bound to `/screens`'s own tooling. Cross-cutting rules (`run-log.sh`,
`lib-orchestrator.sh`) live in the root `CLAUDE.md`.

## Commands

| Command | Purpose |
|---|---|
| `node --test screens/bin/` | Run the `/screens` CLI test suite (`screens.mjs`'s subcommand branches: plan, promote, guards, trust, ...) |
| `node screens/bin/screens.mjs <plan\|up\|down\|android-navigate\|promote\|marketing\|index\|trust\|migrate-layout\|migrate-output\|macos-export>` | `/screens`' deterministic CLI. The catalog goes to `config.output_dir` when set, else `~/Developer/screens/<project>/`, never inside the project (`resolveScreensOutputRoot`). `trust` checks the confirmed command hash. `macos-export` pulls macOS screenshots out of the `.xcresult` bundle, because the macOS UI test runner is sandboxed and cannot write into the project directory (platform-apple.md "macOS: attachment export") |
| `node screens/bin/screens.mjs refresh --project <root> [--platform ios\|web] [--timeout-min 45]` | Unattended iOS or web recapture of the stale or new entries of the platform (`up`, one xcodebuild pass per theme or one Playwright run, `promote`, `index`, `down`). Prints exactly one JSON line `{project, platform, refreshed, changed, reason}` on stdout (everything else goes to stderr); exit 0 only when `reason` is null, else 1 (SIGTERM/SIGINT: 143/130 after killing the driver group and sweeping). Reasons: `no_project`, `platform_unsupported`, `port_in_use`, `locked`, `needs_confirm`, `config_incomplete` (+ `missing`), `disk`, `up_failed`, `driver_failed`, `timeout`, `internal_error`. Detail: SKILL.md "Unattended refresh" |
| `node screens/bin/ui-shots.mjs --url <url> [--out <dir>] [--login-url <url> \| --form-login <url> <user-field> <pass-field> --creds-file <path>]` | Self-check shots for web UI tasks: one browser launch, three PNGs (375 light, 375 dark, 1280 light), prints the final URL per shot and the title; exits 2 (`SELF-CHECK: unreachable`) when login fails or a shot lands on a login page. Reuses the pinned Playwright in `~/.cache/store-assets`, never installs into the project. Run it through `audit/bin/test-lock.sh --cmd`. Tests: `screens/bin/ui-shots.test.mjs` |
