# Rendering goldens

These tests adapt the rendering corpus from `exsurge` commit `79aab18f`. Store
each score in `cases/<name>/source.gabc`; its canvas PNG, SVG and structured
SVG tree baselines live alongside it. Pagination uses per-page files, and
selection cases check canvas only. Glyph and text-style tables live in `tables/`.
Each render uses a fresh document and the appropriate canvas or SVG text
measurement strategy. Flutter's test font (Ahem) supplies deterministic
measurements, so these are exsurgat baselines, not pixel comparisons with
upstream's fake-font snapshots.

Run with `flutter test test/golden`. To accept an intentional rendering change,
review the output and regenerate with `flutter test --update-goldens test/golden`.
The update command overwrites both image and text baselines.

Upstream's browser DOM, fake fontkit/opentype and no-font measurement paths do
not exist in exsurgat. The canvas and canvas-markup inputs are covered by the
corresponding feature cases. Async layout and the boolean fill-container tree
option have no equivalent API; numeric tree zoom is covered. The separate
upstream `test:reference` runner is not applicable: it imports the current
JavaScript source and another JavaScript Git ref, then compares their rendering
on the corpus and random GABC. Exsurgat is a Dart port without that source or
API, so no substitute cross-reference runner is provided.
