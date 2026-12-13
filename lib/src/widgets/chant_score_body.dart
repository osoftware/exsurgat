/// @docImport 'chant_score_view.dart';
/// @docImport '../elements/chant_layout_element.dart';
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../chant_context.dart';
import '../chant_document.dart';
import '../chant_document_layout.dart';
import '../chant_score.dart';
import '../chant_theme.dart';
import '../core.dart';
import '../elements/annotations.dart';
import '../elements/chant_line.dart';
import '../elements/notation/chant_line_break.dart';
import '../elements/notation/clefs/clef.dart';
import '../elements/notation/neumes/neume.dart';
import '../elements/text/drop_cap.dart';

/// How the pages of a paginated chant score are arranged.
enum PageArrangement {
  /// Single continuous score fitted to the parent width.
  /// Ignores [ChantDocumentLayout].
  auto,

  /// Unconstrained width: the score sizes to its content.
  /// Ignores [ChantDocumentLayout].
  slider,

  /// One page at a time.
  /// Use [ChantScoreBody.pageIndex] to select the displayed page.
  /// Page size and margins set by [ChantDocumentLayout] read from GABC header.
  single,

  /// All pages side by side in a horizontal row.
  /// Page size and margins set by [ChantDocumentLayout] read from GABC header.
  row,

  /// All pages stacked vertically in a column.
  /// Page size and margins set by [ChantDocumentLayout] read from GABC header.
  column,

  /// Pages in a grid of facing pairs (2 per row) like in a booklet.
  /// Page size and margins set by [ChantDocumentLayout] read from GABC header.
  facingPairs,
}

/// Renders a read-only chant score from [gabc] source or externally owned
/// [document] editable with [tool].
/// For a scrollable wrapper see [ChantScoreView].
class ChantScoreBody extends StatelessWidget {
  /// Creates a read-only chant score body parsed from [gabc].
  const ChantScoreBody({
    super.key,
    required this.gabc,
    this.theme,
    this.arrangement = PageArrangement.auto,
    this.pageIndex = 0,
    this.pageGap = 24,
    this.pageDecoration,
  }) : document = null,
       tool = null;

  /// Creates an editable chant score body backed by [document].
  const ChantScoreBody.editable({
    super.key,
    required this.document,
    this.theme,
    this.tool,
    this.arrangement = PageArrangement.auto,
    this.pageIndex = 0,
    this.pageGap = 24,
    this.pageDecoration,
  }) : gabc = '';

  /// The gabc source.
  ///
  /// Only used by the default constructor, which creates a [ChantDocument] from
  /// it.
  final String gabc;

  /// The document to edit.
  ///
  /// Only used by [ChantScoreBody.editable].
  final ChantDocument? document;

  /// Theme to apply on the score.
  ///
  /// If provided, overrides the theme defined in [gabc] header.
  final ChantTheme? theme;

  /// Interactive tool for manipulating the editable score.
  ///
  /// Only used by [ChantScoreBody.editable].
  final Tool? tool;

  /// How pages are arranged. Defaults to [PageArrangement.auto].
  final PageArrangement arrangement;

  /// The page displayed when [arrangement] is [PageArrangement.single].
  ///
  /// Ignored by other arrangements. Includes the temporary continuation page
  /// when one is present.
  final int pageIndex;

  /// Gap between pages in paginated arrangements.
  final double pageGap;

  /// Decoration painted behind each page in paginated arrangements.
  ///
  /// Ignored in when [arrangement] is [PageArrangement.auto].
  final Decoration? pageDecoration;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerHover: tool?._handlePointerHover,
      child: RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: tool?.buildGestures() ?? const {},
        child: _ChantScoreRenderObject(this),
      ),
    );
  }
}

class _ScoreTapGestureRecognizer extends TapGestureRecognizer {
  _ScoreTapGestureRecognizer({required super.debugOwner});

  void Function(PointerDownEvent)? onPointerDown;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (state == GestureRecognizerState.ready) onPointerDown?.call(event);
    super.addAllowedPointer(event);
  }
}

class _ChantScoreRenderObject extends LeafRenderObjectWidget {
  const _ChantScoreRenderObject(this.body);

  final ChantScoreBody body;

  @override
  RenderBox createRenderObject(BuildContext context) => RenderChantScore(
    gabc: body.gabc,
    document: body.document,
    theme: body.theme,
    tool: body.tool,
    arrangement: body.arrangement,
    pageIndex: body.pageIndex,
    pageGap: body.pageGap,
    pageDecoration: body.pageDecoration,
  );

  @override
  void updateRenderObject(BuildContext context, RenderChantScore renderObject) {
    super.updateRenderObject(context, renderObject);
    renderObject
      ..gabc = body.gabc
      ..document = body.document
      ..theme = body.theme
      ..tool = body.tool
      ..arrangement = body.arrangement
      ..pageIndex = body.pageIndex
      ..pageGap = body.pageGap
      ..pageDecoration = body.pageDecoration;
  }
}

/// Renders a score.
class RenderChantScore extends RenderBox implements MouseTrackerAnnotation {
  RenderChantScore({
    required String gabc,
    required ChantDocument? document,
    required ChantTheme? theme,
    required this._tool,
    required this._arrangement,
    required this._pageIndex,
    required this._pageGap,
    required this._pageDecoration,
  }) : _gabc = gabc,
       _ownsDocument = document == null,
       _themeOverride = theme {
    _document = document ?? ChantDocument.fromSource(gabc, ChantContext());
    // Reuse the document's context so layout state (fonts, hyphen width,
    // notation list) survives render object recreation, e.g. on tab switches.
    if (theme != null) {
      _document.ctxt.theme = theme;
      _document.theme = theme;
    }
    _document.addListener(_handleDocumentChanged);
    _tool?._attachTo(this);
  }

  String _gabc;
  Tool? _tool;
  ChantTheme? _themeOverride;
  PageArrangement _arrangement;
  int _pageIndex;
  double _pageGap;
  Decoration? _pageDecoration;
  BoxPainter? _pagePainter;

  /// Whether the current arrangement paginates the score.
  bool get _isPaginated => switch (_arrangement) {
    .auto || .slider => false,
    _ => true,
  };

  /// Offsets of each page slot within this render object, valid after layout
  /// in paginated mode.
  final _pageOffsets = <Offset>[];

  /// Size of a single page slot, valid after layout in paginated mode.
  Size _pageSize = Size.zero;

  /// The chant context of the rendered document, shared across render
  /// objects so layout state survives render object recreation.
  ChantContext get _chantContext => _document.ctxt;

  late ChantDocument _document;
  final bool _ownsDocument;
  bool _inLayout = false;
  bool _disposed = false;
  GhostChantLine? _ghostLine;
  bool _hasContinuationPage = false;
  double _continuationPageTop = 0;

  /// Width used for the last chant-line layout, to skip redundant relayouts.
  double? _lastLineWidth;

  /// The gabc source.
  String get gabc => _gabc;
  set gabc(String value) {
    if (value == _gabc) return;
    _gabc = value;
    // Only the default constructor parses gabc; an editable body is backed
    // by an externally provided document and ignores gabc updates.
    if (_ownsDocument) {
      final newDocument = ChantDocument.fromSource(value, _chantContext);
      // The provided theme keeps overriding the one defined in the header.
      if (_themeOverride case final override?) newDocument.theme = override;
      document = newDocument;
    }
  }

  /// The document whose score is rendered and edited.
  ChantDocument get document => _document;
  set document(ChantDocument? value) {
    if (value == null || value == _document) return;
    _document.removeListener(_handleDocumentChanged);
    _document = value;
    _document.addListener(_handleDocumentChanged);
    _lastLineWidth = null;
    _tool?.handleScoreUpdated();
    markNeedsLayout();
  }

  /// The score held by [document].
  ChantScore get score => _document.score;

  int get _displayedPageCount =>
      score.pages.length + (_hasContinuationPage ? 1 : 0);

  double get _trailingTargetRight {
    if (_arrangement != .slider ||
        _tool?.wantsContinuation != true ||
        score.lines.isEmpty ||
        score.notations.isEmpty) {
      return score.lines.isEmpty ? 0 : score.lines.last.staffRight;
    }
    final noteheadWidth =
        _chantContext.glyphPunctumWidth * _chantContext.glyphScaling;
    return score.notations.last.bounds.right + noteheadWidth * 2;
  }

  /// The transient continuation staff requested by the active tool, if any.
  ///
  /// This line is render-owned and is not included in [score.lines] or
  /// [score.pages]. Its score-relative geometry is consistent with
  /// [Tool.pointerToScoreLocal]. It appears for a finite-width staff when
  /// space is limited or the final notation is an explicit line break.
  ChantLine? get continuationLine => _ghostLine;

  void _updateContinuationLine() {
    _ghostLine = null;
    _hasContinuationPage = false;
    _continuationPageTop = 0;
    if (_tool?.wantsContinuation != true ||
        score.lines.isEmpty ||
        score.notations.isEmpty) {
      return;
    }

    final lastLine = score.lines.last;
    final remainingWidth =
        lastLine.staffRight - score.notations.last.bounds.right;
    final noteheadWidth =
        _chantContext.glyphPunctumWidth * _chantContext.glyphScaling;
    if (!lastLine.staffRight.isFinite ||
        (score.notations.last is! ChantLineBreak &&
            remainingWidth >= noteheadWidth * 2)) {
      return;
    }

    var activeClef = score.startingClef ?? lastLine.startingClef!;
    for (final notation in score.notations) {
      if (notation case final Clef clef) activeClef = clef;
    }

    final nextTop =
        lastLine.bounds.y -
        lastLine.origin.y +
        lastLine.bounds.height +
        _chantContext.staffInterval * _chantContext.theme.spaceBetweenSystems;
    final ghostLine = GhostChantLine(
      score,
      width: lastLine.staffRight,
      top: nextTop,
      activeClef: activeClef,
    )..performLayout(_chantContext);
    _ghostLine = ghostLine;

    if (_isPaginated) {
      final page = score.pages.last;
      final ghostBottomOnPage =
          ghostLine.bounds.bottom - ghostLine.origin.y + page.bounds.y;
      if (ghostBottomOnPage > _contentHeight) {
        _hasContinuationPage = true;
        _continuationPageTop = ghostLine.bounds.y - ghostLine.origin.y;
      }
    }
  }

  void _handleDocumentChanged() {
    if (_inLayout || _disposed) return;
    markNeedsLayout();
  }

  /// Interactive tool for manipulating the editable score.
  ///
  /// Only used by [ChantScoreBody.editable].
  Tool? get tool => _tool;
  set tool(Tool? value) {
    if (value == _tool) return;
    _tool?._detachFrom(this);
    _tool = value;
    if (_disposed) return;
    _tool?._attachTo(this);
    markNeedsLayout();
  }

  /// Theme to apply on the score.
  ///
  /// If provided, overrides the theme defined in [gabc] header.
  ChantTheme get theme => _chantContext.theme;
  set theme(ChantTheme? value) {
    if (value == null || value == _chantContext.theme) return;
    _themeOverride = value;
    _chantContext.theme = value;
    _document.theme = value;
    score.needsLayout = true;
    markNeedsLayout();
  }

  /// How pages are arranged. Defaults to [PageArrangement.auto].
  PageArrangement get arrangement => _arrangement;
  set arrangement(PageArrangement value) {
    if (value == _arrangement) return;
    _arrangement = value;
    markNeedsLayout();
  }

  /// The page displayed when [arrangement] is [PageArrangement.single].
  ///
  /// Ignored by other arrangements. Includes the temporary continuation page
  /// when one is present.
  int get pageIndex => _pageIndex;
  set pageIndex(int value) {
    if (value == _pageIndex) return;
    _pageIndex = value;
    markNeedsLayout();
  }

  /// Gap between pages in paginated arrangements.
  double get pageGap => _pageGap;
  set pageGap(double value) {
    if (value == _pageGap) return;
    _pageGap = value;
    markNeedsLayout();
  }

  /// Decoration painted behind each page in paginated arrangements.
  ///
  /// Ignored in when [arrangement] is [PageArrangement.auto].
  Decoration? get pageDecoration => _pageDecoration;
  set pageDecoration(Decoration? value) {
    if (value == _pageDecoration) return;
    _pageDecoration = value;
    _pagePainter?.dispose();
    _pagePainter = value?.createBoxPainter(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void performLayout() {
    _inLayout = true;
    final selection = score.selection;
    switch (_arrangement) {
      case .auto:
        _layoutScore(constraints.maxWidth);
        score.updateSelection(selection);
        _updateContinuationLine();
        _inLayout = false;
        _tool?.handleScoreUpdated();
        final ghostLine = _ghostLine;
        size = constraints.constrain(
          Size(
            score.bounds.width,
            ghostLine == null || ghostLine.bounds.bottom < score.bounds.height
                ? score.bounds.height
                : ghostLine.bounds.bottom,
          ),
        );
      case .slider:
        _layoutScore(0);
        score.updateSelection(selection);
        _ghostLine = null;
        _hasContinuationPage = false;
        _continuationPageTop = 0;
        _inLayout = false;
        _tool?.handleScoreUpdated();
        final width = _trailingTargetRight > score.bounds.width
            ? _trailingTargetRight
            : score.bounds.width;
        size = Size(width, score.bounds.height);
      case .single:
      case .row:
      case .column:
      case .facingPairs:
        _layoutScore(_contentWidth);
        score.paginate(_contentHeight);
        score.updateSelection(selection);
        _updateContinuationLine();
        _inLayout = false;
        _tool?.handleScoreUpdated();
        _layoutPageSlots(_displayedPageCount);
        size = constraints.constrain(_paginatedSize);
    }
  }

  /// The layout settings used in paginated mode, read from the document.
  ChantDocumentLayout get _layout => _document.layout;

  /// Content width available for chant lines: page width minus horizontal
  /// margins.
  double get _contentWidth =>
      _layout.pageWidth.deviceIndependent -
      _layout.marginLeft.deviceIndependent -
      _layout.marginRight.deviceIndependent;

  /// Content height available for chant lines: page height minus vertical
  /// margins.
  double get _contentHeight =>
      _layout.pageHeight.deviceIndependent -
      _layout.marginTop.deviceIndependent -
      _layout.marginBottom.deviceIndependent;

  /// Full page size including margins.
  Size get _fullPageSize => Size(
    _layout.pageWidth.deviceIndependent,
    _layout.pageHeight.deviceIndependent,
  );

  /// Offset of the score content within a page: the left and top margins.
  Offset get _contentOffset => Offset(
    _layout.marginLeft.deviceIndependent,
    _layout.marginTop.deviceIndependent,
  );

  /// Lays out the score's notations and chant lines at [width], skipping the
  /// expensive line rebuild when neither the score nor the width changed.
  /// This makes [performLayout] idempotent for paint-only changes such as
  /// selection or highlight updates.
  void _layoutScore(double width) {
    if (score.needsLayout || width != _lastLineWidth) {
      score.performLayout(_chantContext);
      score.layoutChantLines(_chantContext, width);
      _lastLineWidth = width;
    }
  }

  /// Computes the slot offset of each page for the current arrangement.
  void _layoutPageSlots(int pageCount) {
    _pageOffsets.clear();
    final pageSize = _fullPageSize;
    _pageSize = pageSize;
    final gap = _pageGap;
    switch (_arrangement) {
      case .single:
        _pageOffsets.add(Offset.zero);
      case .row:
        for (var i = 0; i < pageCount; i++) {
          _pageOffsets.add(Offset(i * (pageSize.width + gap), 0));
        }
      case .column:
        for (var i = 0; i < pageCount; i++) {
          _pageOffsets.add(Offset(0, i * (pageSize.height + gap)));
        }
      case .facingPairs:
        // First page alone in the first row (right slot, like a book cover),
        // then pairs of pages. Pages in a pair are separated by a small
        // fixed gutter, while rows use the full page gap.
        const pairGutter = 4.0;
        for (var i = 0; i < pageCount; i++) {
          final row = i == 0 ? 0 : (i + 1) ~/ 2;
          final col = i == 0 ? 1 : (i + 1) % 2;
          _pageOffsets.add(
            Offset(
              col * (pageSize.width + pairGutter),
              row * (pageSize.height + gap),
            ),
          );
        }
      case .auto || .slider:
        break;
    }
  }

  /// Total size occupied by the page slots.
  Size get _paginatedSize {
    if (_pageOffsets.isEmpty) return _pageSize;
    final width = _pageOffsets
        .map((slot) => slot.dx + _pageSize.width)
        .reduce((a, b) => a > b ? a : b);
    final height = _pageOffsets
        .map((slot) => slot.dy + _pageSize.height)
        .reduce((a, b) => a > b ? a : b);
    return Size(width, height);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    _chantContext.attachCanvas(canvas);
    if (!_isPaginated) {
      score.draw(_chantContext);
      _ghostLine?.draw(_chantContext);
      canvas.restore();
      return;
    }
    final pages = score.pages;
    final indices = switch (_arrangement) {
      .single => [_pageIndex.clamp(0, _displayedPageCount - 1)],
      _ => List.generate(_displayedPageCount, (i) => i),
    };
    for (final i in indices) {
      final slot = _pageOffsets[_arrangement == .single ? 0 : i];
      final decoration = _pageDecoration;
      if (decoration != null) {
        _pagePainter ??= decoration.createBoxPainter(markNeedsPaint);
        _pagePainter!.paint(canvas, slot, ImageConfiguration(size: _pageSize));
      }
      canvas.save();
      canvas.translate(
        slot.dx + _contentOffset.dx,
        slot.dy + _contentOffset.dy,
      );
      if (i < pages.length) {
        score.drawPage(_chantContext, pages[i]);
        if (i == pages.length - 1 && !_hasContinuationPage) {
          canvas.save();
          canvas.translate(score.bounds.x, score.bounds.y + pages[i].bounds.y);
          _ghostLine?.draw(_chantContext);
          canvas.restore();
        }
      } else {
        canvas.save();
        canvas.translate(score.bounds.x, score.bounds.y - _continuationPageTop);
        _ghostLine?.draw(_chantContext);
        canvas.restore();
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_isPaginated) {
      final pageLocal = _positionToPageLocal(position);
      if (pageLocal == null) return false;
      final contentLocal = pageLocal - _contentOffset;
      final pageIndex = switch (_arrangement) {
        .single => _pageIndex.clamp(0, _displayedPageCount - 1),
        _ => _pageOffsets.indexWhere(
          (slot) => (slot & _pageSize).contains(position),
        ),
      };
      _hitTestPageIndex = pageIndex;
      try {
        return tool?.hitTestElements(result, position: contentLocal) ??
            super.hitTest(result, position: contentLocal);
      } finally {
        _hitTestPageIndex = null;
      }
    }
    return tool?.hitTestElements(result, position: position) ??
        super.hitTest(result, position: position);
  }

  /// Index of the page a hit test is targeting, or null when not paginated.
  int? _hitTestPageIndex;

  double _scoreTopShiftForPage(int? pageIndex) {
    if (pageIndex == null) return 0;
    if (_hasContinuationPage && pageIndex == score.pages.length) {
      return _continuationPageTop;
    }
    if (pageIndex >= 0 && pageIndex < score.pages.length) {
      return -score.pages[pageIndex].bounds.y;
    }
    return 0;
  }

  /// Maps a local position to the page-local position for hit testing.
  /// Returns null when the position is outside all page slots.
  Offset? _positionToPageLocal(Offset position) {
    if (_pageOffsets.isEmpty) return null;
    final pageSize = _pageSize;
    for (var i = _pageOffsets.length - 1; i >= 0; i--) {
      final slot = _pageOffsets[i] & pageSize;
      if (slot.contains(position)) {
        return position - _pageOffsets[i];
      }
    }
    return null;
  }

  /// Converts a global pointer position to content-local coordinates matching
  /// element bounds (page slot offset and page margins removed). Returns null
  /// when the position is outside all page slots in paginated mode.
  Offset? pointerToContentLocal(Offset globalPosition) {
    final local = globalToLocal(globalPosition);
    if (!_isPaginated) return local;
    final pageLocal = _positionToPageLocal(local);
    if (pageLocal == null) return null;
    return pageLocal - _contentOffset;
  }

  /// Converts a global pointer position to score-relative coordinates,
  /// matching chant-line and continuation-staff bounds. Returns null when the
  /// position is outside all page slots in paginated mode.
  Offset? pointerToScoreLocal(Offset globalPosition) {
    final contentLocal = pointerToContentLocal(globalPosition);
    if (contentLocal == null) return null;
    if (!_isPaginated) return contentLocal;
    final local = globalToLocal(globalPosition);
    final pageIndex = switch (_arrangement) {
      .single => _pageIndex.clamp(0, _displayedPageCount - 1),
      _ => _pageOffsets.indexWhere(
        (slot) => (slot & _pageSize).contains(local),
      ),
    };
    if (pageIndex < 0 || pageIndex >= _displayedPageCount) return null;
    if (_hasContinuationPage && pageIndex == score.pages.length) {
      return Offset(contentLocal.dx, contentLocal.dy + _continuationPageTop);
    }
    return Offset(
      contentLocal.dx,
      contentLocal.dy - score.pages[pageIndex].bounds.y,
    );
  }

  @override
  MouseCursor get cursor => tool?.cursor ?? MouseCursor.defer;

  @override
  PointerEnterEventListener? get onEnter => null;

  @override
  PointerExitEventListener? get onExit => (event) {
    final tool = _tool;
    if (tool != null && identical(tool._renderObject, this)) {
      tool.handlePointerExit(event);
    }
  };

  @override
  bool get validForMouseTracker => _tool != null;

  @override
  void dispose() {
    _disposed = true;
    _tool?._detachFrom(this);
    _pagePainter?.dispose();
    _document.removeListener(_handleDocumentChanged);
    _document.score.removeListener(_handleDocumentChanged);
    _document.score.disposePictureCaches();
    super.dispose();
  }
}

/// A hit-test target identifying an element of the score.
class ChantHitTestTarget<T> implements HitTestTarget {
  const ChantHitTestTarget(this.element);

  final T element;

  @override
  void handleEvent(PointerEvent event, covariant ChantHitTestEntry entry) {}

  @override
  int get hashCode => element.hashCode;

  @override
  bool operator ==(Object other) =>
      other is ChantHitTestTarget && element == other.element;
}

/// An append hit target after the score's current final notation.
///
/// [notationIndex] identifies the current final notation in
/// [ChantScore.notations] when the hit is tested. Resolve it against the
/// current score rather than retaining a notation object across reparses.
/// [position] is the hit position in the score-relative coordinate system
/// returned by [Tool.pointerToScoreLocal].
class ChantAppendTarget {
  /// Creates a target for appending after [notationIndex].
  const ChantAppendTarget({
    required this.notationIndex,
    required this.position,
  });

  /// Index of the score's final notation when this target was hit.
  final int notationIndex;

  /// Position of the hit in score-local coordinates.
  final Offset position;
}

/// Data about a hit test target collected by [Tool.hitTestElements].
class ChantHitTestEntry<T> extends HitTestEntry<ChantHitTestTarget<T>> {
  ChantHitTestEntry(T target, this.renderObject)
    : super(ChantHitTestTarget(target));
  final RenderChantScore renderObject;
}

/// Base class for interactive editing tools.
abstract class Tool {
  RenderChantScore? _renderObject;
  RenderChantScore? _tapRenderObject;
  ChantDocument? _tapDocument;
  String? _tapSource;
  List<ChantHitTestTarget> _tapTargets = const [];

  void _attachTo(RenderChantScore renderObject) {
    _cancelTap();
    final previous = _renderObject;
    if (previous != null && !identical(previous, renderObject)) {
      handleDetach();
    }
    _renderObject = renderObject;
    handleAttach();
  }

  void _detachFrom(RenderChantScore renderObject) {
    if (identical(_renderObject, renderObject)) {
      _cancelTap();
      handleDetach();
      _renderObject = null;
    }
  }

  void _captureTap(PointerDownEvent event) {
    _cancelTap();
    final renderObject = _renderObject;
    if (renderObject == null || !renderObject.attached) return;
    _tapRenderObject = renderObject;
    _tapDocument = renderObject.document;
    _tapSource = renderObject.document.source;
    _tapTargets = hitTestAt(event.position);
  }

  void _finishTap(TapUpDetails details) {
    final renderObject = _tapRenderObject;
    final document = _tapDocument;
    final source = _tapSource;
    final targets = _tapTargets;
    _cancelTap();
    if (renderObject == null ||
        !identical(renderObject, _renderObject) ||
        !renderObject.attached ||
        !identical(renderObject.document, document) ||
        renderObject.document.source != source) {
      return;
    }
    handleTap(details, targets);
  }

  void _cancelTap() {
    _tapRenderObject = null;
    _tapDocument = null;
    _tapSource = null;
    _tapTargets = const [];
  }

  void _handlePointerHover(PointerHoverEvent event) {
    final renderObject = _renderObject;
    if (renderObject == null || !renderObject.attached) return;
    handleHover(event, hitTestAt(event.position));
  }

  /// Whether the tool is attached to a render object.
  bool get attached => _renderObject != null;

  /// Render object that this tool is attached to.
  RenderChantScore get renderObject => _renderObject!;

  /// Document this tool is editing.
  ChantDocument get document => _renderObject!.document;

  /// Score this tool is editing.
  ChantScore get score => renderObject.score;

  /// Chant context of the edited score.
  ChantContext get chantContext => _renderObject!._chantContext;

  /// The page being hit tested, or null when not paginated or on the temporary
  /// continuation page. Set by [RenderChantScore.hitTest] before
  /// [hitTestElements] runs; tools should scope their hit testing to this
  /// page's lines.
  ChantScore? get hitTestPage {
    final index = renderObject._hitTestPageIndex;
    if (index == null || index < 0 || index >= score.pages.length) return null;
    return score.pages[index];
  }

  /// Override this getter to change the cursor display when this tool is active.
  MouseCursor get cursor => MouseCursor.defer;

  /// Whether this tool requests transient continuation affordances.
  ///
  /// Continuation is disabled by default.
  bool get wantsContinuation => false;

  /// Finds score targets at a global position, innermost first.
  ///
  /// The tool must be attached to a laid-out score body.
  List<ChantHitTestTarget> hitTestAt(Offset globalPosition) {
    final result = BoxHitTestResult();
    renderObject.hitTest(
      result,
      position: renderObject.globalToLocal(globalPosition),
    );
    return [
      for (final entry in result.path)
        if (entry is ChantHitTestEntry) entry.target,
    ];
  }

  /// Determines a set of [ChantLayoutElement]s that are located at the given
  /// position or are relevant to it in the order from the innermost to
  /// the outermost.
  bool hitTestElements(BoxHitTestResult result, {required Offset position}) {
    final page = hitTestPage;
    // Pages share score-relative lines; the page's bounds.y cancels its first
    // line's offset, so shift the position down by -bounds.y to get
    // score-relative coordinates for hit testing.
    final pageTopShift = page == null
        ? renderObject._scoreTopShiftForPage(renderObject._hitTestPageIndex)
        : -page.bounds.y;
    final globalPosition = Point(position.dx, position.dy + pageTopShift);
    final lines = page?.lines ?? score.lines;
    final hasFrontMatter = page == null || identical(page, score.pages.first);
    if (hasFrontMatter &&
        (page?.titles?.bounds.containsPoint(globalPosition) ??
            score.titles?.bounds.containsPoint(globalPosition) ??
            false)) {
      for (final t in (page?.titles ?? score.titles)!.elements) {
        if (t.boundsForHitTest.containsPoint(globalPosition)) {
          result.add(ChantHitTestEntry(t, renderObject));
          result.add(ChantHitTestEntry(score, renderObject));
          result.add(BoxHitTestEntry(renderObject, position));
          return true;
        }
      }
    }

    if (score.dropCap case DropCap(:final boundsForHitTest)
        when page == null || identical(page, score.pages.first)) {
      final dropCapBounds = boundsForHitTest.copyWith(
        y: boundsForHitTest.y + score.lines.first.bounds.y,
      );
      if (dropCapBounds.containsPoint(globalPosition)) {
        result.add(ChantHitTestEntry(score.dropCap!, renderObject));
        result.add(ChantHitTestEntry(score, renderObject));
        result.add(BoxHitTestEntry(renderObject, position));
        return true;
      }
      if (score.annotation case Annotations(:final annotations)) {
        final block = score.annotation!.bounds;
        final lineY = score.lines.first.bounds.y;
        for (final a in annotations) {
          final aBounds = a.boundsForHitTest.copyWith(
            y: a.boundsForHitTest.y + block.y + lineY,
            x: a.boundsForHitTest.x + block.x,
          );
          if (aBounds.containsPoint(globalPosition)) {
            result.add(ChantHitTestEntry(a, renderObject));
            result.add(ChantHitTestEntry(score, renderObject));
            result.add(BoxHitTestEntry(renderObject, position));
            return true;
          }
        }
      }
    }

    for (final line in lines) {
      if (line.boundsForHitTest.containsPoint(globalPosition)) {
        final linePosition = Point(
          globalPosition.x - line.bounds.x,
          globalPosition.y - line.bounds.y,
        );
        if (line.startingClef?.boundsForHitTest.containsPoint(linePosition) ??
            false) {
          result.add(ChantHitTestEntry(line.startingClef!, renderObject));
        } else {
          for (final element in line.notations) {
            final elementPosition = Point(
              linePosition.x - element.bounds.x,
              linePosition.y,
            );
            if (element case Neume(:final notes)) {
              var textWasHit = false;
              for (final note in notes) {
                for (final text in [?note.choralSign, ?note.alText]) {
                  if (text.boundsForHitTest.containsPoint(elementPosition)) {
                    result.add(ChantHitTestEntry(text, renderObject));
                    result.add(ChantHitTestEntry(note, renderObject));
                    textWasHit = true;
                    break;
                  }
                }
                if (textWasHit) break;
              }
              if (textWasHit) {
                result.add(ChantHitTestEntry(element, renderObject));
                break;
              }
            }
            if (element.boundsForHitTest.containsPoint(linePosition)) {
              if (element case Neume(:final notes)) {
                for (final note in notes.reversed) {
                  final noteBounds = note.boundsForHitTest.copyWith(
                    x: element.bounds.x + note.bounds.x,
                  );
                  if (noteBounds.containsPoint(linePosition)) {
                    result.add(ChantHitTestEntry(note, renderObject));
                    break;
                  }
                }
              }

              result.add(ChantHitTestEntry(element, renderObject));
              break;
            }
            for (final text in [
              ...element.lyrics,
              ...element.translationText,
              ...element.alText,
            ]) {
              if (text.boundsForHitTest.containsPoint(elementPosition)) {
                result.add(ChantHitTestEntry(text, renderObject));
                result.add(ChantHitTestEntry(element, renderObject));
                break;
              }
            }
          }
        }

        final lastNotation = score.notations.isEmpty
            ? null
            : score.notations.last;
        if (wantsContinuation &&
            lastNotation != null &&
            identical(line, score.lines.last) &&
            globalPosition.x > lastNotation.bounds.right &&
            globalPosition.x <= line.staffRight) {
          result.add(
            ChantHitTestEntry(
              ChantAppendTarget(
                notationIndex: score.notations.length - 1,
                position: Offset(globalPosition.x, globalPosition.y),
              ),
              renderObject,
            ),
          );
        }

        result.add(ChantHitTestEntry(line, renderObject));
      }
    }

    final ghostLine = renderObject.continuationLine;
    final hitPageIndex = renderObject._hitTestPageIndex;
    final ghostPageIndex =
        score.pages.length - (renderObject._hasContinuationPage ? 0 : 1);
    if (wantsContinuation &&
        ghostLine != null &&
        (hitPageIndex == null || hitPageIndex == ghostPageIndex) &&
        ghostLine.boundsForHitTest.containsPoint(globalPosition)) {
      result.add(
        ChantHitTestEntry(
          ChantAppendTarget(
            notationIndex: score.notations.length - 1,
            position: Offset(globalPosition.x, globalPosition.y),
          ),
          renderObject,
        ),
      );
      result.add(ChantHitTestEntry(ghostLine, renderObject));
      result.add(ChantHitTestEntry(score, renderObject));
      result.add(BoxHitTestEntry(renderObject, position));
      return true;
    }

    if (wantsContinuation &&
        renderObject._arrangement == .slider &&
        score.lines.isNotEmpty &&
        score.notations.isNotEmpty) {
      final line = score.lines.last;
      final lastNotation = score.notations.last;
      final lineBounds = line.boundsForHitTest;
      final appendBounds = lineBounds.copyWith(
        width: renderObject._trailingTargetRight - lineBounds.x,
      );
      if (globalPosition.x > lastNotation.bounds.right &&
          appendBounds.containsPoint(globalPosition)) {
        result.add(
          ChantHitTestEntry(
            ChantAppendTarget(
              notationIndex: score.notations.length - 1,
              position: Offset(globalPosition.x, globalPosition.y),
            ),
            renderObject,
          ),
        );
        result.add(ChantHitTestEntry(line, renderObject));
        result.add(ChantHitTestEntry(score, renderObject));
        result.add(BoxHitTestEntry(renderObject, position));
        return true;
      }
    }

    if (renderObject.size.contains(position)) {
      result.add(ChantHitTestEntry(score, renderObject));
      result.add(BoxHitTestEntry(renderObject, position));
      return true;
    }

    return false;
  }

  /// Handles an arena-winning tap. Targets were hit at pointer down and are
  /// ordered from innermost to outermost.
  void handleTap(TapUpDetails details, List<ChantHitTestTarget> targets) {}

  /// Handles a hover and its current innermost-to-outermost hit targets.
  void handleHover(PointerHoverEvent event, List<ChantHitTestTarget> targets) {}

  /// Override this method if you need to do something when the pointer leaves
  /// the score body.
  void handlePointerExit(PointerExitEvent event) {}

  /// Override this method if you need to do something when the tool is attached
  /// to a score body.
  void handleAttach() {}

  /// Called before this tool is detached from its score body.
  void handleDetach() {}

  /// Override this method to rebind state after source reparsing.
  void handleScoreUpdated() {}

  /// Gesture recognizers managed by the score body.
  ///
  /// The default tap recognizer calls [handleTap]. Include
  /// `...super.buildGestures()` when adding recognizers, or omit it to replace
  /// the default tap behavior.
  Map<Type, GestureRecognizerFactory> buildGestures() => {
    _ScoreTapGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<_ScoreTapGestureRecognizer>(
          () => _ScoreTapGestureRecognizer(debugOwner: this),
          (recognizer) => recognizer
            ..onPointerDown = _captureTap
            ..onTapUp = _finishTap
            ..onTapCancel = _cancelTap,
        ),
  };
}
