# audit/hooks tests

Test command moved verbatim from `audit/CLAUDE.md`. Every test is a single script; there is no wrapper that runs all of them.

| Command | Purpose |
|---|---|
| `bash audit/hooks/block-unsafe-push.test.sh` | Pins the push guard: a push to main/master without a fresh marker asks, other branches pass, with a fresh marker it passes, and a marker over a then-untracked file still matches (same `tree-hash.sh` as the marker) |
