# Exsurgat backport board

Open `exsurgat-backport-board` with an absolute `workspacePath` and the shared
`instanceId` `backports-kanban` to reuse the same panel as the triage
and backport agents. On first open, the board imports every commit reachable
from `bbloomf/exsurge`'s `master`
after `v1.24.2`. Refresh adds new commits to Backlog without changing existing
columns or removing previously imported commits. The upstream comparison uses
the public GitHub API and may fail if the network is unavailable or its
unauthenticated rate limit is reached.

Use each card's column selector to move it. The agent actions are `get_board`,
`refresh`, and `move_task` (full commit SHA, column, and optional note). Notes
are shown on cards; omitting the note preserves it and an empty note clears it.
The open board periodically reloads changes made by agent actions.
Done and Not Applicable show the most recently moved tasks first. Older tasks
without recorded move order appear in reverse of their original board order.
Invoke the `exsurgat-backport-triage` skill and provide a commit SHA to evaluate
a task. Bugfix triage can leave an intentionally failing regression test when it
confirms an unfixed bug; feature and refactor decisions require your approval.

Ask to implement a triaged task by commit SHA to invoke the
`exsurgat-backporter` skill. It moves the task to In progress before
implementation and to Done after verification.

Moving a task into Triage using the board sends a request to the session that
opened it to delegate that commit to the triage agent. The request is queued
in that session, not a new session; check its conversation for the agent's
results and questions. Agent action moves do not trigger delegation. A move
already in Triage does not send another request. If sending fails, the task
remains in Triage and the board reports the error; check the session before
retrying to avoid duplicate work.

Private board state
is stored under the Copilot home's `extension-data/exsurgat-backport-board`
directory, keyed by the canonical workspace path. This state is not shared
through Git. If an interrupted writer leaves a `.lock` file, the board reports
the lock path; remove that specific file only after confirming no writer is
using the board.
