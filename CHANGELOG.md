## vNext

* FEATURE: `Tool` can now request `ChantScoreBody` to render extra 
  `GhostChantLine` when the last `ChantLine` is nearly full, facilitating
  space for insertion after the last neume.
* BUGFIX: Read Gregorio `<eu>`, `<nlba>`, `<clear>`, and `<pr>` lyric controls
  instead of rendering them as text.
* BUGFIX: Read Gregorio multi-line GABC header values and recognize `%%+`
  header delimiters; serialize multi-line values with `;;`.
* BUGFIX: Under Chi-Rho clefs, notes on spaces without an explicit `9` now
  use the bottom of the space (as if marked `0`); midpoint pitch conversion
  rounds down.
* FEATURE: Apply GABC `0`/`9` pitch nudges only under Chi-Rho clefs and map
  Chi-Rho staff positions chromatically; recalculate retained notes and
  automatic custodes when clef context changes.
* BUGFIX: Use the correct XMLNS namespace URI.
* BUGFIX: Close open braces at an explicit custos ending the score without
  indexing past the final notation.
* TEST: Add canvas and SVG rendering goldens adapted from upstream, including
  scaled canvas output for the tree zoom case.
* BUGFIX: Prevent a crash when rendering an accented curly brace.
* BUGFIX: Export resized lyric text to SVG without a missing-font-size crash.
* BUGFIX: Preserve repeated lyrics after a double bar when a line wraps.
* BUGFIX: Wrap each text line against its own width, stop at explicit `<br>`
  breaks, and preserve whitespace when wrapping across styled spans.
* BUGFIX: Allow line breaks after syllables ending in `/` or a space, while
  preserving their trailing spacing; give `!/` its unbreakable slash width.
* BUGFIX: Align Spanish lyrics with the first vowel segment and skip silent
  `u` before accented vowels.
* BUGFIX: Make incremental GABC edits match fresh parses for accidentals,
  clefs, offset notes, empty input, and automatic braces; isolate parser state
  between chants.
* PERFORMANCE: Skip unchanged GABC prefixes and suffixes during incremental
  diffing, reuse overlap buffers, avoid temporary line-break lists, and reuse
  mora indices and vowel lookup tables.
* BUGFIX: Keep source indices correct for note-attached above-line text after
  incremental GABC edits.
* PERFORMANCE: Cache text measurements.
* FEATURE: Support Gregorio soft accidentals (`X`, `Y`, and `##`) with
  line-aware visibility.
* FEATURE: Configure negative glyph fill with `ChantTheme.negativeFillColor`
  and the `negative-fill-color` GABC header.
* FEATURE: Support `language` header.
* FEATURE: Render `<tt>` markup in monospace and support Gregorio `<sp>`
  specials with default mappings, including ties and zero-width hyphen.
* FEATURE: Decouple staff height from glyph size.
* BUGFIX: Draw pes quassus lines once and calculate neume bounds from
  positioned connecting lines and inclinata stems.
* BUGFIX: Refresh staff-dependent text sizes whenever staff scaling changes.
* BUGFIX: Preserve other GABC header array entries when editing one entry.
* BUGFIX: Suppress syllable connectors after en or em dashes.
* BUGFIX: Avoid rendering an explicit ending custos twice.
* BUGFIX: Preserve text and explicit line breaks when wrapping text across
  multiple lines.

## 0.4.1

* FEATURE: Church-slavonic syllabifier.
* BUGFIX: Recognize torculus resupinus and torculus resupinus flexus from
  ascending-descending-ascending GABC note sequences.
* BUGFIX: Treat empty syllable as a new word.
* BUGFIX: Fix lyric misplacement in SVG export. 

## 0.4.0

* BREAKING: `Tool` API now relies on `GestureRecognizer` instead of low level 
  `PointerEvent` API allowing it to participate in Gesture Arena.
* BUGFIX: Fixed theme properties from GABC header not loading in
  `ChantDocument.fromSource()`.
* BUGFIX: Fixed duplicate header entries appearing when GABC header keys with
  dots (e.g. `text-style.dropCap.font`) were edited; both dash-case and
  camelCase variants were output instead of one.
* BUGFIX: Refined `ChantTheme` styles overrides rules.
* BUGFIX: Fix stale color of text elements after `ChantTheme` change.


## 0.3.0

* FEATURE (BREAKING): `ChantTheme` now contains `initialLines` (gabc header 
  `initial-lines`) determining how many lines the drop cap spans; 0 disables it. 
  It supersedes the `initial-style` header and the `useDropCap` parameter of 
  `ChantScore`, `ChantScoreBody` and `ChantScoreView`. 
  Legacy `initial-style` is still read as a fallback.
* FEATURE: `ChantTheme` now supports advanced typographic features: 
  small caps, historical forms and ligatures, contextual forms.
* BREAKING: Minimal Dart version increased to 3.13.7
* BUGFIX: Fixed stale text and line metrics after theme or layout change: 
  `ChantDocument` forces a full relayout when the theme or layout is updated.
* BUGFIX: Fixed styling of `TextSpan`s in SVG export.
* BUGFIX: Fixed SVG export of paginated score. 
* BUGFIX: Fixed `TranslationText.endNeume` lost for `[/]` after incremental
  source update of a translation.
* BUGFIX: Fixed translation text keeping a stale horizontal position when its
  `[/]` end moved without the notation being laid out again.

## 0.2.3

* BUGFIX: Fixed stale sourceIndex of syllables after source update.

## 0.2.2

* Insertion preview for any notation element, including note attachments
  (accents, ictus, horizontal episemata, morae)
* Pitch normalisation: `Pitch` accepts out-of-range steps and octaves
* Gabc generation for accidentals, do-flat clefs and horizontal episemata;
  `Mora` and `HorizontalEpisema` track their source position
* `GabcHeader` improvements: entry assignment, `remove()` clearing all key
  variants, `setEntry()` with array support; empty value removes the entry
* `initial-style: 0` header now disables the drop cap
* Parsing, layout and hit testing of choral signs and note-attached
  above-line text
* Export `HorizontalEpisema`, `Accent` and `Ictus` from `internals.dart`
* BUGFIX: Fixed alignment of text with markup
* BUGFIX: Fixed hit testing of dividers and notes
* BUGFIX: Fixed annotation removal and annotation hit-testing
* BUGFIX: Fixed Translation lines not affecting ChantLine total height
* BUGFIX: Fixed sourceIndex for multi-line lyrics
* BUGFIX: Preserved selection of startingClef after reparse
* BUGFIX: Fixed punctum cavum gabc generation
* BUGFIX: Fixed dropCap caching

## 0.2.1

* BUGFIX: Fixed sourceIndex of syllables containing spaces. 

## 0.2.0

* Paginated score rendering: `ChantScore.paginate()` splits the score into
  pages, and `ChantScoreBody`/`ChantScoreView` arrange them in a row, column,
  facing pairs, or a single page via `PageArrangement`
* Page layout (page size, margins) and theme read from GABC header
  (`page-width`, `page-height`, `margin-*`) via `ChantDocumentLayout`

## 0.1.0

* Compile Gregorian chant from GABC source
* Display the sheet as a scrollable or non-scrollable Flutter widget
* Export to SVG or PNG
* Customize layout and colors
