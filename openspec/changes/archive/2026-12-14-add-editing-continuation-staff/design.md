# Design

## Context

See the proposal and `editing-continuation-staff` spec. `ChantScore.layoutChantLines` creates lines only for existing notations. `RenderChantScore` paints and hit-tests those lines and derives page slots from the score's real pages. A document's `ChantContext` is reused by render objects; tool attachment alone currently does not invalidate layout.

## Goals / Non-Goals

**Goals:**

- Offer a generic target and consistent coordinates for any opted-in tool.
- Keep editor-only geometry isolated from shared document, export, and actual pagination state.

**Non-Goals:**

- Decide note, divider, or other application-specific source edits.
- Force a line break or guarantee that a click on the continuation staff will render there after reflow.

## Decisions

1. **Request per rendered tool, not per document.** Add a default-off tool capability consumed by the render object. A tool switch or document replacement invalidates the relevant editor layout and paint state. A mutable `ChantContext` flag was considered, but its document-shared lifetime can leak the editing state across views.

2. **Use a render-owned `GhostChantLine`.** After actual line layout and pagination, compute a trailing append hit region and create a visually distinguishable continuation staff as a `ChantLine` subclass when below the specified threshold or following a final explicit line break. Reuse line bounds, staff metrics, active clef, hit testing, and insertion preview behavior. The ghost remains outside `score.lines` and `score.pages`; adding it to those shared collections was rejected because it would mingle editing state with real pagination and export. Extract drawing subroutines or introduce subclass hooks where needed to skip irrelevant notation, drop-cap, and annotation rendering, while preserving ordinary line rendering and picture-cache behavior.

   Expose explicit end-of-score append semantics for both the ghost line and the trailing append region, including an anchor for the current final notation. Refresh or resolve the anchor against the current score after reparse rather than retaining stale notation objects. The ghost is an empty visual line, not a source of notation or an implicit insertion anchor.

   Draw the ghost staff with a diagonal linear opacity gradient from 30% at the upper-left of its drawing bounds to zero at the midpoint between that corner and the point at the right edge one staff interval below the bottom line. Draw insertion previews separately at their normal opacity and retain the full staff hit area, including transparent areas.

3. **Keep page slots and coordinate conversion aware of a virtual page.** If the staff cannot fit in the last real page's content area, expose a temporary editing page in the active arrangement, including navigation in single-page mode. Page painting, sizing, hit testing, transforms, and pointer-to-score conversion must agree on this page. The actual score page list remains unchanged. If it fits, place the staff after the last real line on the existing page. In unlimited-width mode, keep the trailing append target but do not create a near-full staff.

4. **Recompute from the final laid-out score.** Use the right edge of the final actual notation on the last line and two scaled standard punctum widths. Recompute after source, width, theme, pagination, and tool changes. Reuse normal line spacing, staff count, clef, and transforms. Distinguish the trailing append region from existing notation hits, so tools preserve their existing interactions.

## Risks / Trade-offs

- [Shared document layout and picture caches] -> Keep virtual geometry render-owned; test independent views, invalidation, and preview cleanup.
- [Subclassing and drawing refactors change ordinary lines] -> Reuse focused drawing hooks and verify normal line drawing, previews, and picture-cache invalidation with regression tests.
- [Virtual page coordinates differ by arrangement] -> Test row, column, facing pairs, single-page navigation, zoom, and a staff that fits on the real last page.
- [Visual preview can differ from committed location] -> Document natural reflow; the continuation staff is an append affordance, not a forced-break promise.
- [Ghost anchor becomes stale after reparse] -> Refresh or resolve it against the current score and leave source editing to tools.

## Migration Plan

Ship the default-off API and rendering behavior first. Existing clients remain unchanged; Guido opts in separately. Reverting the opt-in restores prior editor behavior without a source migration.
