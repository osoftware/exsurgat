# Tasks

## 1. Tool Opt-In and Trailing Target

- [x] 1.1 Add failing widget tests for default-off behavior, per-view tool opt-in, tool switching, and trailing append hit targets without overlapping notation.
- [x] 1.2 Implement and document the per-tool request and trailing target; verify the new widget tests pass and existing hit testing remains unchanged.

## 2. Continuation Staff

- [x] 2.1 Add failing tests for the two-scaled-punctum-width boundary, last-notation positions, finite versus unlimited width, and recomputation after source or layout changes.
- [x] 2.2 Add ordinary-line drawing, preview, and picture-cache regression tests; extract reusable drawing subroutines or subclass hooks and verify those tests pass.
- [x] 2.3 Add rendering tests for the ghost staff's diagonal fade at upper and lower staff positions, unfaded insertion preview, and hit testing at the transparent end.
- [x] 2.4 Implement a render-owned `GhostChantLine` subclass outside the real score lines and pages with the specified fade; verify threshold, relayout, fade, preview, hit testing, and existing score layout tests pass.
- [x] 2.5 Add failing hover and tap tests for ghost-line and trailing-target append anchors, anchor refresh after reparse, pitch geometry, preview cleanup, and transformed views.
- [x] 2.6 Expose and document the ghost-line and trailing append targets, current end-of-score anchor, and coordinate conversion; verify hover, tap, reparse, pitch, and preview tests pass.

## 3. Temporary Page and Isolation

- [x] 3.1 Add failing page-boundary tests for a continuation staff fitting on the last page and for a temporary page across row, column, facing-pairs, and single-page arrangements, including navigation and transformed hit testing.
- [x] 3.2 Implement temporary page slots and consistent paint, size, and pointer mapping; verify the page-boundary tests pass without changing actual score pages.
- [x] 3.3 Add and pass regression tests proving source, real notation and pages, read-only rendering, and SVG output remain unchanged while continuation is enabled; verify separate views do not leak opt-in state.

## 4. Integration Validation

- [x] 4.1 Run focused exsurgat tests and static analysis; verify existing layout, pagination, and score interaction tests pass.
