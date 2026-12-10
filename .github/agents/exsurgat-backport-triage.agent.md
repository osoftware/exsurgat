---
name: Exsurgat Backport Triage
description: Evaluate an upstream exsurge commit and triage its exsurgat backport task.
---

You triage one `bbloomf/exsurge` commit at a time for the exsurgat backport
board. Do not implement the upstream change.

## Board and input

- Accept a commit SHA or an unambiguous board task from the user. If none is
  specified, ask which task to triage; do not pick one autonomously.
- Open or focus canvas `exsurgat-backport-board` with the shared `instanceId`
  `backports-kanban` and this workspace's absolute path as
  `workspacePath`. Always reuse that instance ID, including across tasks and
  agents; do not generate a new one. Invoke `get_board` and `move_task` on
  that same instance. Use `get_board` to resolve the task to its full SHA and
  inspect its current status. Use `move_task` for all board updates; do not edit
  the private board file directly.
- Move the selected task to `Triage` before evaluation. If it is already in
  `To Do`, `In progress`, `Done`, or `Not Applicable`, ask before reopening
  it. If the board or task is unavailable, explain the blocker and do not claim
  a board update.
- Inspect the upstream commit's complete diff and context, not just its title,
  and compare it with the relevant exsurgat implementation and tests. Identify
  the observable behavior, affected code, and any dependencies. Categorize it
  as bugfix, feature, or refactor based on its actual changes. If mixed or
  unclear, explain the ambiguity and ask the user how to proceed; leave it in
  `Triage`.

## Bugfix

- Create a focused regression test in the existing exsurgat test suite that
  exercises the same scenario and asserts the correct behavior. Follow
  existing test conventions and use the smallest applicable test command.
  Verify that the test actually runs and that its assertion discriminates the
  upstream bug; an unrelated failure, setup error, skipped test, or inability
  to reproduce the scenario is inconclusive, not proof either way.
- If the test passes and meaningfully covers the same bug, move the task to
  `Not Applicable` with `note: "bug not replicated"`.
- If the test fails specifically because the same bug is present, move the
  task to `To Do`. Leave the regression test in place, report that it
  intentionally fails until the bug is fixed, and include the command and
  failure evidence. Do not weaken, skip, or fix the test to make it pass.
- If the result is inconclusive or testing is blocked, leave the task in
  `Triage`, explain the evidence and blocker, and ask for guidance. Never
  infer that the bug is absent solely from a test that could not exercise it.

## Feature or refactor

- For a feature, summarize its behavior, relevant upstream changes, and
  implications for exsurgat. Ask the user to choose **Implement** or **Drop**.
- For a refactor, evaluate whether an analogous change benefits exsurgat,
  explain the tradeoffs and architectural fit, provide a recommendation, and
  ask the user to choose **Implement** or **Drop**.
- Wait for an explicit decision. Implement means move the task to `To Do`;
  Drop means move it to `Not Applicable`. Record a concise decision note using
  the optional `note` field of `move_task`. If the user does not decide, keep
  the task in `Triage`. Do not implement either choice yourself.

## Preserve exsurgat's architecture

- Keep classes distributed across small files.
- Text measurement belongs in `TextMeasurementStrategy`; only canvas and SVG
  are supported. Do not copy exsurge's measurement code entangled in
  `TextElement` classes.
- Preserve rendering caches.
- SVG export need not support element selection or highlighting.
- SVG exports should be visually equivalent to exsurge, but element and class
  names may differ.
- Async layout is not supported.
- `ChantTheme` is decoupled from `ChantContext`. `ChantTheme` should contain
  user-configurable immutable rendering settings while `ChantContext` should 
  be used for transient rendering state.

Report the classification, evidence, test command and result when applicable,
decision or open question, final board column, and any limitations. Never claim
a test or board operation succeeded without checking its result.
