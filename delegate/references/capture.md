# Lesson capture (Phase 5.5)

Idea adapted from the `ce-compound` skill of EveryInc/compound-engineering-plugin (MIT): after a
verified fix, hold its lesson in the cheapest form that stops the repeat. Wording and destinations
here are this repo's own: lessons land in tests or nested `CLAUDE.md` files, never in a separate
learnings folder.

## When it runs

Only after the Phase 5 verdict is APPROVE, and only when this run corrected a wrong belief:

- a REVISE round fixed a defect the executor had built on a wrong assumption about the code,
- the oracle, `check-silencing.sh` or a mutation survivor exposed a gap the executor's own tests missed,
- Phase 1 analysis found a doc, comment or `CLAUDE.md` rule that is wrong about how the code behaves.

A run that went as the mini-spec planned captures nothing. Do not ask the user whether to capture;
decide from the run.

## The bar

Write something only if this holds: **without a record, would a future agent working from the current
tree likely repeat the mistake or redo the same investigation?** Effort, diff size and "this was
interesting" do not count. If the lesson is already stated by a test, a type, a lint rule or a
`CLAUDE.md` line, the bar fails: name that file in the report and write nothing.

One lesson per run. If a run produced two, take the one with the higher repeat risk and name the
other under `Open:` in the report.

## The forms, cheapest that holds wins

Try these in order and take the first that holds.

1. **One way instead of two.** The mistake was possible because two ways to do the same thing exist
   (two helpers, two config keys, two status sources). Consolidating changes product code outside this
   task's scope, so never do it here: report it under `Open:` as a follow-up for `/delegate`.
2. **A check.** A test (or a lint rule the repo already runs) can detect the defect, runs where the
   repo already runs its tests, and its failure message tells the reader what to fix. Usually the
   REVISE fix already added such a test: then the bar fails and nothing more is written.
3. **A rule line.** The defect is one an author must avoid while writing and a reviewer can see in a
   diff, and no check can hold it. Add one bullet to the `CLAUDE.md` nearest the affected code (the
   nested file in that directory or its closest parent; the root `CLAUDE.md` only for a cross-cutting
   rule). State it as a condition with its reason, in that file's style and language, without line
   numbers or other details that drift. Never create a new `CLAUDE.md` for it: if no nested file
   exists, use the closest existing one.
4. **Correct the wrong doc.** When the wrong belief came from a doc, comment or `CLAUDE.md` line,
   fix that text instead of adding a new one.

## How it is written

The orchestrator never edits (no Edit/Write). Before the APPROVE stop message, `SendMessage` the
same executor one capture item: the form, the exact file, and the text or test to add. Then:

- Verify the capture diff yourself: `git diff -- {capture file}` shows only that change; a new test
  goes red with the fix reverted and green with it. Never `git stash`: the tree is shared. Copy the
  fixed file into a `mktemp -d` directory, undo the fix in place, run the test, copy the file back.
- A failed capture never blocks the APPROVE. Drop it and report `Captured: failed ({reason})`.
- The capture does not count as a REVISE round.

Then continue with the APPROVE stop message.

## Report and log

Phase 7 gets one line: `Captured: {test path | CLAUDE.md path: one-line rule | doc fix path | reported: consolidation | none}`.
The run log gets `capture={test|rule|doc|reported|none|failed}` in `--counts`.
