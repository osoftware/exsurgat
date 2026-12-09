# Exsurgat backport board

Open `exsurgat-backport-board` with an absolute `workspacePath`. On first open,
the board imports every commit reachable from `bbloomf/exsurge`'s `master`
after `v1.24.2`. Refresh adds new commits to Backlog without changing existing
columns or removing previously imported commits. The upstream comparison uses
the public GitHub API and may fail if the network is unavailable or its
unauthenticated rate limit is reached.

Use each card's column selector to move it. The agent actions are `get_board`,
`refresh`, and `move_task` (full commit SHA and column). Private board state
is stored under the Copilot home's `extension-data/exsurgat-backport-board`
directory, keyed by the canonical workspace path. This state is not shared
through Git. If an interrupted writer leaves a `.lock` file, the board reports
the lock path; remove that specific file only after confirming no writer is
using the board.
