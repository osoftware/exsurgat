import 'package:exsurgat/exsurgat.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';

class _ContinuationTool extends Tool {
  final taps = <List<ChantHitTestTarget>>[];
  final hovers = <List<ChantHitTestTarget>>[];

  @override
  bool get wantsContinuation => true;

  @override
  void handleTap(TapUpDetails details, List<ChantHitTestTarget> targets) {
    taps.add(targets);
  }

  @override
  void handleHover(PointerHoverEvent event, List<ChantHitTestTarget> targets) {
    hovers.add(targets);
  }
}

class _NoContinuationTool extends Tool {}

String pageSource(String pageHeight) =>
    '''
page-width: 2in;
page-height: $pageHeight;
margin-left: 0.5in;
margin-right: 0.5in;
margin-top: 0.25in;
margin-bottom: 0.25in;
%%
A(c)
''';

RenderChantScore createPaginatedRender(
  PageArrangement arrangement, {
  String pageHeight = '1.5in',
  int pageIndex = 0,
}) {
  return RenderChantScore(
    gabc: '',
    document: ChantDocument.fromSource(pageSource(pageHeight)),
    theme: null,
    tool: _ContinuationTool(),
    arrangement: arrangement,
    pageIndex: pageIndex,
    pageGap: 24,
    pageDecoration: null,
  );
}

void layoutRender(RenderChantScore renderObject) {
  renderObject.layout(
    const BoxConstraints(maxWidth: 10000, maxHeight: 10000),
    parentUsesSize: true,
  );
}

void main() {
  test('continuation fits on the last page without adding a page', () {
    final renderObject = createPaginatedRender(
      PageArrangement.row,
      pageHeight: '3in',
    );
    addTearDown(renderObject.dispose);
    layoutRender(renderObject);

    expect(renderObject.score.pages, hasLength(1));
    expect(renderObject.continuationLine, isNotNull);
    expect(renderObject.size.width, closeTo(2 * 96, 0.5));
    expect(renderObject.size.height, closeTo(3 * 96, 0.5));
  });

  test(
    'temporary page occupies an arrangement slot without changing score',
    () {
      final cases = {
        PageArrangement.row: const Size(2 * 192 + 24, 144),
        PageArrangement.column: const Size(192, 2 * 144 + 24),
        PageArrangement.facingPairs: const Size(2 * 192 + 4, 2 * 144 + 24),
      };

      for (final entry in cases.entries) {
        final renderObject = createPaginatedRender(entry.key);
        layoutRender(renderObject);
        expect(renderObject.score.pages, hasLength(1));
        expect(renderObject.size.width, closeTo(entry.value.width, 0.5));
        expect(renderObject.size.height, closeTo(entry.value.height, 0.5));
        renderObject.dispose();
      }
    },
  );

  testWidgets('single-page navigation exposes transformed continuation page', (
    tester,
  ) async {
    final document = ChantDocument.fromSource(pageSource('1.5in'));
    final tool = _ContinuationTool();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: Transform.translate(
            offset: const Offset(30, 40),
            child: Transform.scale(
              scale: 1.25,
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 192,
                height: 144,
                child: ChantScoreBody.editable(
                  document: document,
                  tool: tool,
                  arrangement: PageArrangement.single,
                  pageIndex: 1,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final line = tool.renderObject.continuationLine!;
    final contentX = line.staffRight - 1;
    final contentY = line.origin.y - tool.chantContext.staffInterval * 4;
    final localPosition = Offset(
      document.layout.marginLeft.deviceIndependent + contentX,
      document.layout.marginTop.deviceIndependent + contentY,
    );
    final globalPosition = tool.renderObject.localToGlobal(localPosition);
    final target = tool
        .hitTestAt(globalPosition)
        .map((hit) => hit.element)
        .whereType<ChantAppendTarget>()
        .single;
    expect(target.notationIndex, tool.score.notations.length - 1);
    expect(
      target.position.dy,
      tool.renderObject.pointerToScoreLocal(globalPosition)!.dy,
    );

    await tester.tapAt(globalPosition);
    await tester.pumpAndSettle();
    expect(
      tool.taps.single.map((hit) => hit.element),
      contains(isA<ChantAppendTarget>()),
    );
  });

  testWidgets('temporary continuation is hit only on its displayed page', (
    tester,
  ) async {
    for (final arrangement in [
      PageArrangement.row,
      PageArrangement.column,
      PageArrangement.facingPairs,
      PageArrangement.single,
    ]) {
      final document = ChantDocument.fromSource(pageSource('1.5in'));
      final tool = _ContinuationTool();

      Future<void> showPage(int pageIndex) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: ChantScoreBody.editable(
                document: document,
                tool: tool,
                arrangement: arrangement,
                pageIndex: pageIndex,
                pageGap: 24,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await showPage(0);
      final line = tool.renderObject.continuationLine!;
      final ghostY = line.boundsForHitTest.y + 2;
      final x =
          document.layout.marginLeft.deviceIndependent + line.staffRight - 1;
      final phantom = Offset(
        x,
        document.layout.marginTop.deviceIndependent +
            document.score.pages.last.bounds.y +
            ghostY,
      );
      expect(
        const Rect.fromLTWH(0, 0, 192, 144).contains(phantom),
        isTrue,
        reason:
            'phantom $phantom, ghost ${line.boundsForHitTest}, page '
            '${document.score.pages.last.bounds}',
      );
      final phantomGlobal = tool.renderObject.localToGlobal(
        phantom +
            (arrangement == PageArrangement.facingPairs
                ? const Offset(196, 0)
                : Offset.zero),
      );
      final phantomTargets = tool.hitTestAt(phantomGlobal);
      expect(
        phantomTargets.map((hit) => hit.element),
        isNot(contains(same(line))),
        reason: '$arrangement must not hit the ghost on a real page',
      );
      expect(
        phantomTargets.map((hit) => hit.element),
        isNot(contains(isA<ChantAppendTarget>())),
        reason: '$arrangement must not append from the phantom position',
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      await mouse.moveTo(phantomGlobal);
      await tester.pump();
      expect(
        tool.hovers.last.map((hit) => hit.element),
        isNot(contains(isA<ChantAppendTarget>())),
      );
      await tester.tapAt(phantomGlobal);
      expect(
        tool.taps.last.map((hit) => hit.element),
        isNot(contains(isA<ChantAppendTarget>())),
      );

      if (arrangement == PageArrangement.single) await showPage(1);
      final slot = switch (arrangement) {
        PageArrangement.row => const Offset(216, 0),
        PageArrangement.column => const Offset(0, 168),
        PageArrangement.facingPairs => const Offset(0, 168),
        _ => Offset.zero,
      };
      final actual = Offset(
        x,
        document.layout.marginTop.deviceIndependent +
            ghostY -
            line.bounds.y +
            line.origin.y,
      );
      final actualGlobal = tool.renderObject.localToGlobal(slot + actual);
      final actualTargets = tool.hitTestAt(actualGlobal);
      expect(
        actualTargets.map((hit) => hit.element),
        contains(same(tool.renderObject.continuationLine)),
      );
      expect(
        actualTargets.map((hit) => hit.element),
        contains(isA<ChantAppendTarget>()),
      );
      await mouse.moveTo(actualGlobal);
      await tester.pump();
      expect(
        tool.hovers.last.map((hit) => hit.element),
        contains(isA<ChantAppendTarget>()),
      );
      await tester.tapAt(actualGlobal);
      expect(
        tool.taps.last.map((hit) => hit.element),
        contains(isA<ChantAppendTarget>()),
      );
      await mouse.removePointer();
    }
  });

  testWidgets('fitting continuation remains interactive on the real page', (
    tester,
  ) async {
    final document = ChantDocument.fromSource(pageSource('3in'));
    final tool = _ContinuationTool();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 192,
            height: 288,
            child: ChantScoreBody.editable(
              document: document,
              tool: tool,
              arrangement: PageArrangement.single,
              pageIndex: 0,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final line = tool.renderObject.continuationLine!;
    final localPosition = Offset(
      document.layout.marginLeft.deviceIndependent + line.staffRight - 1,
      document.layout.marginTop.deviceIndependent +
          line.bounds.y -
          tool.chantContext.staffInterval * 4,
    );
    final target = tool
        .hitTestAt(tool.renderObject.localToGlobal(localPosition))
        .map((hit) => hit.element)
        .whereType<ChantAppendTarget>()
        .single;
    expect(target.notationIndex, tool.score.notations.length - 1);
    expect(tool.score.pages, hasLength(1));
  });

  test('continuation leaves document source, pages, and SVG unchanged', () {
    final source = pageSource('1.5in');
    final document = ChantDocument.fromSource(source);
    final baseline = RenderChantScore(
      gabc: '',
      document: document,
      theme: null,
      tool: null,
      arrangement: PageArrangement.row,
      pageIndex: 0,
      pageGap: 24,
      pageDecoration: null,
    );
    layoutRender(baseline);
    final baselineSvg = document.score
        .createSvgNode(document.ctxt)
        .toXmlString();
    final notationCount = document.score.notations.length;
    final lineCount = document.score.lines.length;
    final pageLineCounts = document.score.pages
        .map((page) => page.lines.length)
        .toList();
    baseline.dispose();

    final enabled = RenderChantScore(
      gabc: '',
      document: document,
      theme: null,
      tool: _ContinuationTool(),
      arrangement: PageArrangement.row,
      pageIndex: 0,
      pageGap: 24,
      pageDecoration: null,
    );
    layoutRender(enabled);
    expect(enabled.continuationLine, isNotNull);
    expect(document.source, source);
    expect(document.score.notations, hasLength(notationCount));
    expect(document.score.lines, hasLength(lineCount));
    expect(
      document.score.pages.map((page) => page.lines.length),
      pageLineCounts,
    );
    expect(
      document.score.createSvgNode(document.ctxt).toXmlString(),
      baselineSvg,
    );
    enabled.dispose();

    final readOnly = RenderChantScore(
      gabc: source,
      document: null,
      theme: null,
      tool: null,
      arrangement: PageArrangement.row,
      pageIndex: 0,
      pageGap: 24,
      pageDecoration: null,
    );
    layoutRender(readOnly);
    expect(readOnly.continuationLine, isNull);
    expect(readOnly.score.pages, hasLength(1));
    readOnly.dispose();
  });

  testWidgets('continuation request does not leak between shared views', (
    tester,
  ) async {
    final document = ChantDocument.fromSource(pageSource('1.5in'));
    final enabled = _ContinuationTool();
    final disabled = _NoContinuationTool();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: Row(
            children: [
              SizedBox(
                width: 192,
                height: 144,
                child: ChantScoreBody.editable(
                  key: const ValueKey('continuation-on'),
                  document: document,
                  tool: enabled,
                  arrangement: PageArrangement.row,
                ),
              ),
              SizedBox(
                width: 192,
                height: 144,
                child: ChantScoreBody.editable(
                  key: const ValueKey('continuation-off'),
                  document: document,
                  tool: disabled,
                  arrangement: PageArrangement.row,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(enabled.renderObject.continuationLine, isNotNull);
    expect(disabled.renderObject.continuationLine, isNull);
    expect(document.score.pages, hasLength(1));
  });
}
