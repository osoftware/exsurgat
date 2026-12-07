/// @docImport 'widgets/chant_score_body.dart';
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import 'ast.dart';
import 'chant_context.dart';
import 'core.dart' as core;
import 'elements/annotations.dart';
import 'elements/chant_layout_element.dart';
import 'elements/chant_line.dart';
import 'elements/notation/chant_notation_element.dart';
import 'elements/notation/clefs/clef.dart';
import 'elements/notation/dividers/insertion_cursor.dart';
import 'elements/notation/neumes/neume.dart';
import 'elements/notation/neumes/note.dart';
import 'elements/notation/text_only.dart';
import 'elements/text/drop_cap.dart';
import 'elements/text/text_element.dart';
import 'elements/text/titles.dart';
import 'gabc.dart';
import 'language.dart';
import 'quick_svg.dart';

/// A selection state for a [ChantScore], tracking which elements are selected
/// and where an insertion cursor should be displayed.
class Selection {
  Selection({
    this.element = const ElementSelection(),
    this.line = const LineSelection(),
    this.text = const TextElementSelection(),
    this.highlight,
  });

  /// The element-level selection, containing the indices of elements in [ChantScore.notes].
  final ElementSelection element;

  /// The line-level selection, containing indices of lines in [ChantScore.lines]
  final LineSelection line;

  /// Text selection, containing references to [TextElement]s.
  final TextElementSelection text;

  final ElementHighlight? highlight;

  /// Returns a copy of this selection with the given fields replaced.
  /// Passing `null` for [highlight] clears it; other fields fall back to the
  /// current values when the argument is omitted.
  Selection copyWith({
    ElementSelection? element,
    LineSelection? line,
    TextElementSelection? text,
    ElementHighlight? highlight,
  }) => Selection(
    element: element ?? this.element,
    line: line ?? this.line,
    text: text ?? this.text,
    highlight: highlight,
  );

  dynamic get insertion => element.insertion;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Selection) return false;
    if (!_sameIndices(element.indices, other.element.indices)) return false;
    if (!_sameIndices(line.indices, other.line.indices)) return false;
    if (!_sameIndices(text.elements, other.text.elements)) return false;
    final ha = highlight;
    final hb = other.highlight;
    if ((ha == null) != (hb == null)) return false;
    if (ha != null && (ha.element != hb!.element || ha.color != hb.color)) {
      return false;
    }
    return insertion == other.insertion;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(element.indices),
    Object.hashAllUnordered(line.indices),
    Object.hashAllUnordered(text.elements),
    highlight?.element,
    highlight?.color,
    insertion,
  );

  static bool _sameIndices(Set<Object?> a, Set<Object?> b) =>
      a.length == b.length && a.every(b.contains);
}

/// The element-level portion of a [Selection].
class ElementSelection {
  const ElementSelection({this.indices = const {}, this.insertion});

  /// The indices of the selected elements in [ChantScore.notes] array.
  final Set<int> indices;

  /// The insertion cursor location, if any.
  final dynamic insertion;
}

/// The line-level portion of a [Selection].
class LineSelection {
  const LineSelection({this.indices = const {}});

  /// The indices of the selected lines in [ChantScore.lines] array.
  final Set<int> indices;
}

/// Text element portion of a [Selection].
class TextElementSelection {
  const TextElementSelection({this.elements = const {}});

  /// Selected text elements.
  final Set<TextElement> elements;
}

/// Which element to highlight without selecting and in what color.
///
/// Highlighting a neume also highlights its notes.
class ElementHighlight {
  const ElementHighlight(this.element, this.color);

  /// Highlighted element.
  final ChantLayoutElement element;

  /// Color to set in [ChantLayoutElement.highlight].
  final ui.Color color;
}

/// A chant score, the main document type produced by parsing gabc source.
class ChantScore extends ChangeNotifier {
  /// Creates a new [ChantScore] from the given [words].
  ///
  /// If `ctxt.theme.initialLines` is greater than 0, then a drop cap is
  /// created for the first syllable of the score.
  ChantScore({
    ChantContext? ctxt,
    List<Word> words = const [],
    GabcHeader? header,
  }) : words = List.of(words) {
    if (ctxt != null) updateHeader(ctxt, header);
    if (ctxt != null) updateNotations(ctxt);
  }

  /// The mappings that describe how the gabc source maps to exsurge notations.
  List<Word> words;

  /// The chant lines (systems) that make up the score, created during layout.
  List<ChantLine> lines = [];

  /// A flattened array of all notes and notation elements in the score, for
  /// O(1) access by index.
  List<ChantLayoutElement> notes = [];

  /// A flattened array of all notations in the score.
  List<ChantNotationElement> notations = [];

  /// The number of staff lines (typically 4 for Gregorian chant).
  int staffLineCount = 4;

  /// The titles (supertitle, title, subtitle, etc.) for the score.
  Titles? titles;

  /// The starting clef for the score.
  Clef? startingClef;

  /// The drop cap element, if any.
  DropCap? dropCap;

  /// The annotation element, if any.
  Annotations? annotation;

  /// Whether the score has been compiled (laid out).
  bool compiled = false;

  /// Whether automatic coloring (e.g., for rubrics) is enabled.
  bool autoColoring = true;

  /// Whether the score needs to be laid out again.
  bool needsLayout = true;

  /// Whether to extend the staff lines of the last system to the right edge.
  bool extendLastSystemStaffLines = true;

  /// The bounding box of the score, valid after chant lines are created.
  core.Rect bounds = core.Rect();

  /// Whether the score has lyrics.
  bool hasLyrics = false;

  /// Whether the score has above-lines text.
  bool hasAboveLinesText = false;

  /// Whether the score has translations.
  bool hasTranslations = false;

  /// The current selection state, if any.
  Selection? selection;

  /// The element that the insertion cursor should be drawn after, if any.
  ChantLayoutElement? insertionElement;

  /// When [mergeAnnotationWithTextLeft] is active and there is no drop cap,
  /// this holds the merged text-left element that overrides the title's
  /// text-left.
  TextLeftRight? overrideTextLeft;

  /// The pages of the score, created by [paginate]. Initially contains just
  /// this score.
  late List<ChantScore> pages;

  /// Make a copy of the score, only including the specified lines.
  ///
  /// [startLine] is the starting index (inclusive) and [endLine] is the
  /// ending index (exclusive). The lines are shared, not copied, and their
  /// bounds are never modified.
  ///
  /// [pageTop] is the score-relative y of the page's first line top
  /// (`firstLine.bounds.y - firstLine.origin.y`). The page's bounds.y is set
  /// to cancel that offset so the page renders starting at the top.
  ChantScore copyLines(int startLine, int endLine, [double pageTop = 0]) {
    final result = ChantScore()
      ..lines = lines.sublist(startLine, endLine)
      ..bounds = bounds.clone();
    final lastLine = result.lines.isEmpty ? null : result.lines.last;
    result.bounds = result.bounds.copyWith(
      y: -pageTop,
      height: lastLine == null
          ? 0
          : lastLine.bounds.bottom - pageTop - lastLine.origin.y,
    );
    if (startLine == 0) {
      result.titles = titles;
      result.dropCap = dropCap;
      result.annotation = annotation;
    }
    return result;
  }

  /// Updates text elements horming the header.
  void updateHeader(ChantContext ctxt, GabcHeader? header) {
    final language = resolveLanguage(header?['language']);
    if (ctxt.defaultLanguage != language) {
      ctxt.defaultLanguage = language;
      needsLayout = true;
      for (final notation in notations) {
        notation.needsLayout = true;
      }
    }

    if (header != null) {
      titles = Titles(
        ctxt,
        this,
        title: header['title'],
        subtitle: header['subtitle'],
        supertitle: header['supertitle'],
        textLeft: header['textLeft'],
        textRight: header['textRight'],
      );
      if (header['annotation'] != null || header['mode'] != null) {
        annotation = Annotations(ctxt, [
          ...header['annotationArray'] ?? [?header['annotation']],
          ?header['mode'],
        ]);
      } else {
        annotation = null;
      }
    }
    notifyListeners();
  }

  /// Updates the selection state of the score.
  ///
  /// Selection is paint-only state: this does not notify listeners (which
  /// would trigger a full relayout). Callers that need a repaint should call
  /// [RenderChantScore.markNeedsPaint] afterwards.
  void updateSelection(Selection? selection) {
    if (this.selection == selection) return;
    final previousSelection = this.selection ?? Selection();
    this.selection = selection;
    final elementSelection = selection?.element ?? ElementSelection();
    final selectedIndices = elementSelection.indices;
    var insertion = elementSelection.insertion;
    if (insertion == null &&
        selectedIndices.length == 1 &&
        selectedIndices.first >= 0 &&
        notes[selectedIndices.first] is TextOnly) {
      // if there is only one selection, and its a text only, it should display
      // as an insertion cursor:
      insertion = {'afterElementIndex': selectedIndices.first};
    }

    // update the selected elements so that they can be given a .selected class
    // when rendered
    for (var i = 0; i < notes.length; ++i) {
      final element = notes[i];
      element.selected = selectedIndices.contains(i);
    }

    final clef = startingClef?.model ?? startingClef;
    if (clef != null) {
      clef.selected = selectedIndices.contains(-1);
    }

    for (var i = 0; i < lines.length; ++i) {
      lines[i].insertionCursor = null;
      lines[i].selected = selection?.line.indices.contains(i) ?? false;
    }

    // update the insertion cursor, so it can be drawn on the correct system
    insertionElement = null;
    ChantLine? insertionLine;
    if (insertion != null) {
      if (insertion['chantLine'] is int) {
        insertionLine = lines[insertion['chantLine'] as int];
        insertionElement = insertionLine.startingClef;
        insertionLine.insertionCursor = InsertionCursor();
      } else if (insertion['afterElementIndex'] is int) {
        insertionElement = notes[insertion['afterElementIndex'] as int];
        if (insertionElement == null) {
          insertionLine = lines[0];
          insertionElement = insertionLine.startingClef;
        } else if (insertionElement case Note(:final neume)) {
          insertionElement = neume;
        }
        insertionLine ??=
            (insertionElement as dynamic).line ?? lines[lines.length - 1];
        insertionLine!.insertionCursor = InsertionCursor();
      }
    }

    for (final e in previousSelection.text.elements) {
      e.selected = false;
    }
    for (final e in selection?.text.elements ?? <TextElement>{}) {
      e.selected = true;
    }

    void setHighlight(ElementHighlight? highlight, ui.Color? color) {
      final element = highlight?.element;
      if (element == null) return;
      element.highlight = color;
      if (element case Neume(:final notes)) {
        for (final note in notes) {
          note.highlight = color;
        }
      }
    }

    setHighlight(previousSelection.highlight, null);
    setHighlight(selection?.highlight, selection?.highlight?.color);
  }

  /// Updates the internal notations arrays from the current [words].
  void updateNotations(ChantContext ctxt) {
    // flatten all mappings into one array for O(1) access to notations
    notations = [];
    notes = [];
    hasLyrics = false;
    hasAboveLinesText = false;
    hasTranslations = false;
    final elementSelection = selection?.element ?? ElementSelection();
    final selectedIndices = elementSelection.indices;
    var nonNoteElementCount = 0;

    // find the starting clef...
    // start with a default clef in case the notations don't provide one.
    startingClef = null;

    for (var i = 0; i < words.length; i++) {
      final mapping = words[i];
      for (var j = 0; j < mapping.notations.length; j++) {
        final notation = mapping.notations[j];
        notation.score = this;
        notation.word = mapping;

        if (startingClef == null) {
          if (notation is Neume) {
            startingClef = Clef.defaultClef();
          } else if (notation is Clef) {
            startingClef = notation;
            continue;
          }
        }

        notation.notationIndex = notations.length;
        notations.add(notation);
        if (!hasLyrics && notation.hasLyrics) hasLyrics = true;
        if (!hasAboveLinesText && notation.alText.isNotEmpty) {
          hasAboveLinesText = true;
        }
        if (!hasTranslations && notation.translationText.isNotEmpty) {
          hasTranslations = true;
        }

        // Update this.notes and find element indices:
        final elements = notation is Neume ? notation.notes : [notation];
        for (final element in elements) {
          final elementIndex = notes.length;
          notes.add(element);
          if (element case ChantNotationElement e) {
            e.elementIndex = elementIndex;
          }
          if (element is Note) {
            element.elementIndex = elementIndex;
            element.noteIndex = elementIndex - nonNoteElementCount;
          } else {
            ++nonNoteElementCount;
          }
          element.selected = selectedIndices.contains(elementIndex);
        }
      }
    }

    // if we've reached this far and we *still* don't have a clef, then there
    // aren't even any neumes in the score. still, set the default clef just
    // for good measure
    startingClef ??= Clef.defaultClef();
    startingClef!.elementIndex = -1;
    // The starting clef is not part of notes, so its selection state must be
    // re-applied here; updateSelection short-circuits when the Selection
    // object is unchanged after a reparse.
    startingClef!.selected = selectedIndices.contains(-1);

    // update drop cap
    if (ctxt.theme.initialLines > 0) {
      recreateDropCap(ctxt);
    } else {
      dropCap = null;
    }

    needsLayout = true;

    notifyListeners();
  }

  /// Recreates the drop cap from the first notation with lyrics.
  void recreateDropCap(ChantContext ctxt) {
    dropCap = null;

    // find the first notation with lyrics to use
    for (var i = 0; i < notations.length; i++) {
      final notation = notations[i];
      if (notation.hasLyrics && notation.lyrics[0].spans.isNotEmpty) {
        final lyrics = notation.lyrics[0];
        if (ctxt.theme.initialLines > 0) {
          dropCap = lyrics.generateDropCap(ctxt);
        } else {
          lyrics.dropCap = null;
          lyrics.generateSpansFromText(ctxt, lyrics.originalText);
        }
        notation.needsLayout = true;
        return;
      }
    }
  }

  void _initializeLayout(ChantContext ctxt) {
    // setup the context
    ctxt.activeClef = startingClef;
    ctxt.notations = notations;
    ctxt.currNotationIndex = 0;
    ctxt.staffLineCount = staffLineCount;

    dropCap?.recalculateMetrics(ctxt);

    annotation?.recalculateMetrics(ctxt);
  }

  /// Lays out the score.
  void performLayout(ChantContext ctxt, {bool force = false}) {
    if (!force && needsLayout == false) return; // nothing to do here!

    ctxt.updateHyphenWidth();

    _initializeLayout(ctxt);

    for (var i = 0; i < notations.length; i++) {
      final notation = notations[i];
      if (force || notation.needsLayout) {
        ctxt.currNotationIndex = i;
        notation.performLayout(ctxt);
      }
    }

    needsLayout = false;
  }

  /// Lays out the chant lines (systems) of the score to fit within [width].
  ///
  /// Call [performLayout] before calling this one.
  void layoutChantLines(
    ChantContext ctxt,
    double width, [
    void Function(ChantScore)? finishedCallback,
  ]) {
    // Any relayout invalidates cached line pictures: bump the epoch (so
    // surviving lines' signatures mismatch) and dispose the old lines'
    // pictures.
    ctxt.layoutEpoch++;
    for (final line in lines) {
      line.disposePictureCache();
    }
    lines = [];

    if (ctxt.mergeAnnotationWithTextLeft != null &&
        annotation != null &&
        dropCap == null) {
      overrideTextLeft = TextLeftRight(ctxt, '', 'textLeft');
      final mergedSpans = ctxt.mergeAnnotationWithTextLeft!([
        ...annotation!.annotations.map((a) => a.spans),
        ?titles?.textLeft?.spans,
      ]);
      overrideTextLeft!.spans = mergedSpans.cast();
    } else {
      overrideTextLeft = null;
    }

    var y = width > 0 ? titles?.layoutTitles(ctxt, width) ?? 0 : 0.0;
    var currIndex = 0;

    ctxt.activeClef = startingClef;

    final spaceBetweenSystems =
        ctxt.staffInterval * ctxt.theme.spaceBetweenSystems;

    do {
      final line = ChantLine(this);

      line.buildFromChantNotationIndex(ctxt, currIndex, width, lines.length);
      currIndex = line.notationsStartIndex + line.numNotationsOnLine;
      line.performLayout(ctxt);
      line.elementIndex = lines.length;
      lines.add(line);

      line.bounds = line.bounds.copyWith(y: -line.bounds.y + y);
      y += line.bounds.height + spaceBetweenSystems;
    } while (currIndex < notations.length);

    if (dropCap case final DropCap dc when ctxt.theme.initialLines > 1) {
      y += _layoutMultiLineDropCap(ctxt, dc, y - spaceBetweenSystems);
    }

    final firstLine = lines[0];

    bounds = core.Rect.fromXYWH(0, 0, firstLine.bounds.width, 0);
    bounds = bounds.copyWith(height: y - spaceBetweenSystems);

    pages = [this];

    if (selection != null) {
      updateSelection(selection);
    }

    if (finishedCallback != null) finishedCallback(this);
  }

  /// Aligns [dc] to the baseline of the `ctxt.theme.initialLines`-th line and
  /// places the annotation above it.
  ///
  /// When there are fewer lines than that, the baseline is
  /// extrapolated as if the last line was repeated. Lines are shifted down
  /// when the drop cap reaches above the first one.
  ///
  /// Returns how much the total height of the lines grew.
  double _layoutMultiLineDropCap(
    ChantContext ctxt,
    DropCap dc,
    double contentBottom,
  ) {
    final initialLines = ctxt.theme.initialLines;
    final first = lines.first;
    final lastIndex = math.min(initialLines, lines.length) - 1;
    final last = lines[lastIndex];
    final missingLines = initialLines - 1 - lastIndex;
    final lineStride =
        last.bounds.height +
        ctxt.staffInterval * ctxt.theme.spaceBetweenSystems;
    final baseline =
        last.bounds.y +
        missingLines * lineStride +
        last.lyricLineBaseline -
        first.bounds.y;

    final top = baseline - dc.origin.y + dc.baselineOffset(ctxt);
    dc.bounds = dc.bounds.copyWith(
      y: ctxt.textMeasurer.align == .baseline ? baseline : top,
    );

    final annotationTop = first.layoutAnnotation(ctxt, baseline);
    final newTop = math.min(top, annotationTop ?? top);
    final extraTop = math.max(0.0, first.notationBounds.y - newTop);
    if (extraTop > 0) {
      first.notationBounds = first.notationBounds.copyWith(
        y: newTop,
        height: first.notationBounds.height + extraTop,
      );
      first.bounds = first.bounds.copyWith(
        y: first.bounds.y + extraTop,
        height: first.bounds.height + extraTop,
      );
      first.origin = core.Point(first.origin.x, first.origin.y + extraTop);
      for (final line in lines.skip(1)) {
        line.bounds = line.bounds.copyWith(y: line.bounds.y + extraTop);
      }
    }

    final dropCapBottom = first.bounds.y + top + dc.bounds.height;
    final extraBottom = math.max(0.0, dropCapBottom - contentBottom - extraTop);
    return extraTop + extraBottom;
  }

  /// Paginates the score into pages that fit within [height].
  ///
  /// Pages share the original lines (bounds untouched). Each page's bounds.y
  /// cancels its first line's score-relative offset so the page renders
  /// starting at the top.
  ///
  /// Call [layoutChantLines] befor calling this one.
  void paginate(double height) {
    pages = [];
    var pageTop = 0.0;
    var startLineIndex = 0;
    for (var i = 1; i < lines.length; ++i) {
      final line = lines[i];
      final pageHeight = line.bounds.bottom - pageTop - line.origin.y;

      if (pageHeight > height) {
        // this line will be the first on the new page
        pages.add(copyLines(startLineIndex, i, pageTop));
        startLineIndex = i;
        pageTop = line.bounds.y - line.origin.y;
      }
    }
    pages.add(copyLines(startLineIndex, lines.length, pageTop));
  }

  /// Disposes the cached pictures of all chant lines.
  ///
  /// Call when the score is no longer rendered (e.g. the owning render
  /// object is disposed) to release native picture resources.
  void disposePictureCaches() {
    for (final line in lines) {
      line.disposePictureCache();
    }
  }

  /// Draws the score to the canvas in [ctxt].
  void draw(ChantContext ctxt, {double scale = 1}) {
    final canvas = ctxt.canvas;

    canvas.save();
    canvas.scale(scale, scale);
    canvas.translate(bounds.x, bounds.y);

    titles?.draw(ctxt);

    for (var i = 0; i < lines.length; i++) {
      lines[i].draw(ctxt);
    }

    canvas.restore();
  }

  /// Draws a single page (created by [paginate]) to the canvas.
  ///
  /// The page shares the original lines whose bounds are score-relative; the
  /// page's bounds.y cancels the first line's offset, so translating by
  /// -bounds.y renders the page starting at the top.
  void drawPage(ChantContext ctxt, ChantScore page, {double scale = 1}) {
    final canvas = ctxt.canvas;

    canvas.save();
    canvas.scale(scale, scale);
    canvas.translate(bounds.x, bounds.y);
    canvas.translate(0, page.bounds.y);

    if (identical(page, pages.first)) titles?.draw(ctxt);

    for (final line in page.lines) {
      line.draw(ctxt);
    }

    canvas.restore();
  }

  /// Draws the score as a raster image with optional [scale].
  Future<ui.Image> createImage(ChantContext ctxt, {double scale = 1}) {
    final recorder = ui.PictureRecorder();
    ctxt.attachCanvas(ui.Canvas(recorder));
    draw(ctxt, scale: scale);
    return recorder.endRecording().toImage(
      (bounds.width * scale).toInt(),
      (bounds.height * scale).toInt(),
    );
  }

  /// Returns the SVG attributes for the root `<svg>` element.
  Map<String, dynamic> getSvgProps(ChantContext ctxt, [double? zoom]) {
    double? width;
    double? height;
    if (zoom != null) {
      width = zoom * bounds.width;
    } else {
      width = bounds.width;
      height = bounds.height;
    }
    // if zoom is truthy but not a num, width and height are undefined
    return {
      'xmlns': QuickSvg.ns,
      'xmlns:xlink': QuickSvg.xlink,
      'version': '1.1',
      'class': 'ChantScore${ctxt.editable ? ' EditableChantScore' : ''}',
      'width': width,
      'height': height,
      'viewBox': [-bounds.x, -bounds.y, bounds.width, bounds.height].join(' '),
    };
  }

  /// Creates an [XmlElement] rendering of the score.
  XmlElement createSvgNode(ChantContext ctxt) {
    // create defs section
    final defs = ctxt.defsNode.copy();
    if (ctxt.stylingMode == .css) defs.children.add(ctxt.createStyleNode());

    final svgNode = QuickSvg.createNode('svg', getSvgProps(ctxt), [
      defs,
      ?titles?.createSvgNode(ctxt, titles!),
      for (final l in lines) l.createSvgNode(ctxt),
    ]);

    return svgNode;
  }

  /// Creates an [SvgTreeNode] representing the score.
  SvgTreeNode createSvgTree(ChantContext ctxt, [double? zoom]) {
    // create defs section
    final node = [
      QuickSvg.createSvgTree('defs', {}, [
        ...ctxt.makeDefs.map((makeDef) => makeDef()),
        ctxt.createStyleTree(),
      ]),
    ];

    if (titles != null) node.add(titles!.createSvgTree(ctxt));

    for (var i = 0; i < lines.length; i++) {
      // ChantLine.createSvgTree is currently commented out in the Dart port;
      // call it dynamically so the score compiles regardless.
      node.add(lines[i].createSvgTree(ctxt));
    }

    final g = QuickSvg.createSvgTree('g', {}, node);
    final svgProps = getSvgProps(ctxt, zoom);
    svgProps['data-source'] = this;
    return QuickSvg.createSvgTree('svg', svgProps, g);
  }

  /// Creates a separate [XmlElement] for each chant line (system).
  List<XmlElement> createSvgNodeForEachLine(ChantContext ctxt) {
    final node = <XmlElement>[];

    var top = 0.0;
    for (var i = 0; i < lines.length; i++) {
      final defsCopy = ctxt.defsNode.copy();
      defsCopy.children.add(ctxt.createStyleNode());
      final lineFragment = <XmlNode>[
        defsCopy,
        lines[i].createSvgNode(ctxt, null, top),
      ];
      final height = lines[i].bounds.height + ctxt.staffInterval * 1.5;
      var g = QuickSvg.createNode('g', {}, lineFragment);
      g = QuickSvg.createNode('svg', {
        'xmlns': QuickSvg.ns,
        'version': '1.1',
        'class': 'ChantScore',
        'width': bounds.width,
        'height': height,
        'viewBox': [0, 0, bounds.width, height].join(' '),
      }, g);
      node.add(g);
      top += height;
    }
    return node;
  }
}
