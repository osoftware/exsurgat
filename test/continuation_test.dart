import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:exsurgat/exsurgat.dart';
import 'package:exsurgat/internals.dart';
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

RenderChantScore createRenderScore(
  String source, {
  required PageArrangement arrangement,
  ChantTheme? theme,
}) {
  final document = ChantDocument.fromSource(source);
  return RenderChantScore(
    gabc: '',
    document: document,
    theme: theme,
    tool: _ContinuationTool(),
    arrangement: arrangement,
    pageIndex: 0,
    pageGap: 24,
    pageDecoration: null,
  );
}

void layoutAtWidth(RenderChantScore renderObject, double width) {
  renderObject.layout(
    BoxConstraints(maxWidth: width, maxHeight: 2000),
    parentUsesSize: true,
  );
}

Future<ui.Image> renderLine(
  ChantContext ctxt,
  ChantLine line, {
  required int width,
  required int height,
}) async {
  final recorder = ui.PictureRecorder();
  ctxt.attachCanvas(ui.Canvas(recorder));
  ctxt.canvas.save();
  ctxt.canvas.translate(0, 100 - line.bounds.y);
  line.draw(ctxt);
  ctxt.canvas.restore();
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  return image;
}

int alphaAt(ui.Image image, int x, int y, ByteData bytes) =>
    bytes.getUint8((y * image.width + x) * 4 + 3);

void main() {
  test('ghost line supports normal and repeated polymorphic layout', () {
    final renderObject = createRenderScore(
      '%%\nA(c)',
      arrangement: PageArrangement.auto,
    );
    addTearDown(renderObject.dispose);
    layoutAtWidth(renderObject, 300);
    final score = renderObject.score;
    final activeClef = score.lines.last.startingClef!;
    final ChantLine line = GhostChantLine(
      score,
      width: 200,
      top: 100,
      activeClef: activeClef,
    );

    line.performLayout(renderObject.document.ctxt);
    expect(line.staffRight, 200);
    expect(line.bounds.y - line.origin.y, closeTo(100, 0.001));
    expect(line.notations, isEmpty);
    expect(line.startingClef, isNot(same(activeClef)));
    expect(line.startingClef!.line, same(line));
    final bounds = line.bounds;

    line.performLayout(renderObject.document.ctxt);
    expect(line.bounds.y, closeTo(bounds.y, 0.001));
    expect(line.bounds.height, closeTo(bounds.height, 0.001));
  });

  test(
    'continuation threshold uses the final notation and scaled notehead',
    () {
      final renderObject = createRenderScore(
        '%%\nA(c)',
        arrangement: PageArrangement.auto,
        theme: ChantTheme(initialLines: 0),
      );
      addTearDown(renderObject.dispose);

      layoutAtWidth(renderObject, 300);
      final finalNotation = renderObject.score.notations.last;
      final scaledNoteheadWidth =
          renderObject.document.ctxt.glyphPunctumWidth *
          renderObject.document.ctxt.glyphScaling;
      final threshold = scaledNoteheadWidth * 2;

      layoutAtWidth(renderObject, finalNotation.bounds.right + threshold + 1);
      expect(
        renderObject.score.lines.last.staffRight -
            renderObject.score.notations.last.bounds.right,
        greaterThanOrEqualTo(threshold),
      );
      expect(renderObject.continuationLine, isNull);

      layoutAtWidth(renderObject, finalNotation.bounds.right + threshold);
      expect(
        renderObject.score.lines.last.staffRight -
            renderObject.score.notations.last.bounds.right,
        closeTo(threshold, 0.01),
      );
      expect(renderObject.continuationLine, isNull);

      layoutAtWidth(renderObject, finalNotation.bounds.right + threshold - 1);
      expect(
        renderObject.score.lines.last.staffRight -
            renderObject.score.notations.last.bounds.right,
        lessThan(threshold),
      );
      expect(renderObject.continuationLine, isNotNull);
    },
  );

  test('continuation recomputes when finite layout width changes', () {
    final renderObject = createRenderScore(
      '%%\nA(c)',
      arrangement: PageArrangement.auto,
      theme: ChantTheme(initialLines: 0),
    );
    addTearDown(renderObject.dispose);

    layoutAtWidth(renderObject, 300);
    final notationRight = renderObject.score.notations.last.bounds.right;
    final threshold =
        2 *
        renderObject.document.ctxt.glyphPunctumWidth *
        renderObject.document.ctxt.glyphScaling;

    layoutAtWidth(renderObject, notationRight + threshold + 1);
    expect(renderObject.continuationLine, isNull);
    layoutAtWidth(renderObject, notationRight + threshold - 1);
    expect(renderObject.continuationLine, isNotNull);
    layoutAtWidth(renderObject, 300);
    expect(renderObject.continuationLine, isNull);
  });

  test('a final explicit line break shows a ghost despite remaining space', () {
    for (final marker in ['z', 'Z']) {
      for (final source in [
        '%%\nA(c$marker)',
        '%%\nA(c$marker) \n',
        '%%\nA(c)($marker)',
      ]) {
        final renderObject = createRenderScore(
          source,
          arrangement: PageArrangement.auto,
          theme: ChantTheme(initialLines: 0),
        );
        addTearDown(renderObject.dispose);
        layoutAtWidth(renderObject, 300);

        expect(renderObject.score.notations.last, isA<ChantLineBreak>());
        final lastLine = renderObject.score.lines.last;
        final remainingWidth =
            lastLine.staffRight -
            renderObject.score.notations.last.bounds.right;
        expect(
          remainingWidth,
          greaterThan(
            2 *
                renderObject.document.ctxt.glyphPunctumWidth *
                renderObject.document.ctxt.glyphScaling,
          ),
        );
        expect(renderObject.continuationLine, isNotNull, reason: source);
      }
    }
  });

  test('unlimited-width layout keeps no continuation staff', () {
    for (final source in ['%%\nA(c)', '%%\nA(cz)']) {
      final renderObject = createRenderScore(
        source,
        arrangement: PageArrangement.slider,
      );
      addTearDown(renderObject.dispose);

      renderObject.layout(
        const BoxConstraints(maxWidth: 1000, maxHeight: 2000),
        parentUsesSize: true,
      );

      expect(renderObject.continuationLine, isNull, reason: source);
    }
  });

  testWidgets('unlimited-width layout retains its trailing append target', (
    tester,
  ) async {
    final tool = _ContinuationTool();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: ChantScoreBody.editable(
            document: ChantDocument.fromSource('%%\nA(c)'),
            tool: tool,
            arrangement: PageArrangement.slider,
            theme: ChantTheme(initialLines: 0),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final lastNotation = tool.score.notations.last;
    final line = tool.score.lines.last;
    final localPosition = Offset(
      lastNotation.bounds.right +
          tool.chantContext.glyphPunctumWidth * tool.chantContext.glyphScaling,
      line.bounds.y - line.origin.y + line.bounds.height / 2,
    );
    final targets = tool.hitTestAt(
      tool.renderObject.localToGlobal(localPosition),
    );
    expect(tool.renderObject.continuationLine, isNull);
    expect(
      targets.map((target) => target.element),
      contains(isA<ChantAppendTarget>()),
    );
    expect(tool.renderObject.size.width, greaterThan(tool.score.bounds.width));
  });

  test(
    'ghost staff uses the current fade while previews stay unfaded',
    () async {
      final renderObject = createRenderScore(
        '%%\nA(c)',
        arrangement: PageArrangement.auto,
        theme: ChantTheme(initialLines: 0),
      );
      addTearDown(renderObject.dispose);
      layoutAtWidth(renderObject, 300);
      final notationRight = renderObject.score.notations.last.bounds.right;
      final threshold =
          2 *
          renderObject.document.ctxt.glyphPunctumWidth *
          renderObject.document.ctxt.glyphScaling;
      layoutAtWidth(renderObject, notationRight + threshold - 1);
      final ctxt = renderObject.document.ctxt..usePictureCache = false;
      final ghostLine = renderObject.continuationLine! as GhostChantLine;
      final imageWidth = ghostLine.staffRight.ceil();
      final normalImage = await renderLine(
        ctxt,
        renderObject.score.lines.last,
        width: imageWidth,
        height: 200,
      );
      final ghostImage = await renderLine(
        ctxt,
        ghostLine,
        width: imageWidth,
        height: 200,
      );
      addTearDown(normalImage.dispose);
      addTearDown(ghostImage.dispose);
      final normalBytes = (await normalImage.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final ghostBytes = (await ghostImage.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final staffY = (100 - ctxt.staffInterval * 7).round();
      final leftRatio =
          alphaAt(ghostImage, 1, staffY, ghostBytes) /
          alphaAt(normalImage, 1, staffY, normalBytes);
      final quarterX = ghostLine.staffRight ~/ 4;
      final quarterRatio =
          alphaAt(ghostImage, quarterX, staffY, ghostBytes) /
          alphaAt(normalImage, quarterX, staffY, normalBytes);
      final middleX = ghostLine.staffRight ~/ 2;
      final middleRatio =
          alphaAt(ghostImage, middleX, staffY, ghostBytes) /
          alphaAt(normalImage, middleX, staffY, normalBytes);
      final rightX = ghostLine.staffRight.floor() - 1;
      final rightRatio =
          alphaAt(ghostImage, rightX, staffY, ghostBytes) /
          alphaAt(normalImage, rightX, staffY, normalBytes);
      expect(leftRatio, closeTo(0.28, 0.04));
      expect(quarterRatio, closeTo(0.24, 0.04));
      expect(middleRatio, closeTo(0.20, 0.04));
      expect(rightRatio, closeTo(0.10, 0.04));

      final lowerStaffY = (100 - ctxt.staffInterval * 3).round();
      final lowerLeftRatio =
          alphaAt(ghostImage, 1, lowerStaffY, ghostBytes) /
          alphaAt(normalImage, 1, lowerStaffY, normalBytes);
      final lowerMiddleRatio =
          alphaAt(ghostImage, middleX, lowerStaffY, ghostBytes) /
          alphaAt(normalImage, middleX, lowerStaffY, normalBytes);
      expect(lowerLeftRatio, closeTo(0.06, 0.04));
      expect(lowerMiddleRatio, lessThan(0.05));

      final finalNotation = renderObject.score.notations.last;
      finalNotation.bounds = finalNotation.bounds.copyWith(
        x: ghostLine.staffRight - finalNotation.bounds.width,
      );
      ghostLine.insertionPreview = finalNotation;
      final previewImage = await renderLine(
        ctxt,
        ghostLine,
        width: imageWidth,
        height: 200,
      );
      addTearDown(previewImage.dispose);
      final previewBytes = (await previewImage.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final previewStart =
          (ghostLine.staffRight - finalNotation.bounds.width - 2).floor();
      final previewAlpha = [
        for (var y = 0; y < 200; y++)
          for (var x = previewStart; x < imageWidth; x++)
            alphaAt(previewImage, x, y, previewBytes),
      ].reduce((a, b) => a > b ? a : b);
      expect(previewAlpha, greaterThan(100));
    },
  );

  testWidgets('transparent end of ghost staff remains hit-testable', (
    tester,
  ) async {
    final tool = _ContinuationTool();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 30,
            height: 400,
            child: ChantScoreBody.editable(
              document: ChantDocument.fromSource('%%\nA(c)'),
              tool: tool,
              theme: ChantTheme(initialLines: 0),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final line = tool.renderObject.continuationLine!;
    final localPosition = Offset(
      line.staffRight - 1,
      line.bounds.y - tool.chantContext.staffInterval * 4,
    );
    final targets = tool.hitTestAt(
      tool.renderObject.localToGlobal(localPosition),
    );
    expect(
      targets.map((target) => target.element),
      contains(isA<ChantAppendTarget>()),
    );
    expect(
      targets.map((target) => target.element),
      contains(isA<GhostChantLine>()),
    );
  });

  testWidgets('ghost clicks use current append anchor and transformed pitch', (
    tester,
  ) async {
    final document = ChantDocument.fromSource('%%\nA(c)');
    final tool = _ContinuationTool();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: Transform.translate(
            offset: const Offset(30, 40),
            child: Transform.scale(
              scale: 1.5,
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 100,
                height: 400,
                child: ChantScoreBody.editable(document: document, tool: tool),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final line = tool.renderObject.continuationLine!;
    final localPosition = Offset(
      line.staffRight - 1,
      line.bounds.y - tool.chantContext.staffInterval * 4,
    );
    final globalPosition = tool.renderObject.localToGlobal(localPosition);
    final expectedScorePosition = tool.renderObject.pointerToScoreLocal(
      globalPosition,
    );
    final hover = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hover.addPointer(location: globalPosition);
    await hover.moveTo(globalPosition);
    await tester.pump();
    expect(
      tool.hovers.last.map((target) => target.element),
      contains(isA<ChantAppendTarget>()),
    );
    expect(
      tool.hovers.last.map((target) => target.element),
      contains(isA<GhostChantLine>()),
    );

    await tester.tapAt(globalPosition);
    await tester.pumpAndSettle();
    final appendTarget = tool.taps.single
        .map((target) => target.element)
        .whereType<ChantAppendTarget>()
        .single;
    expect(appendTarget.notationIndex, tool.score.notations.length - 1);
    expect(appendTarget.position.dy, expectedScorePosition!.dy);
    expect(
      tool.taps.single.map((target) => target.element),
      contains(isA<GhostChantLine>()),
    );
    await hover.removePointer();
  });

  testWidgets('trailing append target is available to hover and tap', (
    tester,
  ) async {
    final tool = _ContinuationTool();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 400,
            child: ChantScoreBody.editable(
              document: ChantDocument.fromSource('%%\nA(c)'),
              tool: tool,
              theme: ChantTheme(initialLines: 0),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final lastNotation = tool.score.notations.last;
    final line = tool.score.lines.last;
    final localPosition = Offset(
      lastNotation.bounds.right + 1,
      line.bounds.y - tool.chantContext.staffInterval * 3,
    );
    final globalPosition = tool.renderObject.localToGlobal(localPosition);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: globalPosition);
    await mouse.moveTo(globalPosition);
    await tester.pump();
    expect(
      tool.hovers.last.map((target) => target.element),
      contains(isA<ChantAppendTarget>()),
    );

    await tester.tapAt(globalPosition);
    await tester.pumpAndSettle();
    final appendTarget = tool.taps.single
        .map((target) => target.element)
        .whereType<ChantAppendTarget>()
        .single;
    expect(appendTarget.notationIndex, tool.score.notations.length - 1);
    await mouse.removePointer();
  });

  testWidgets('reparse refreshes append anchor and clears old preview', (
    tester,
  ) async {
    final document = ChantDocument.fromSource('%%\nA(c)');
    final tool = _ContinuationTool();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 30,
            height: 400,
            child: ChantScoreBody.editable(document: document, tool: tool),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final staleLine = tool.renderObject.continuationLine!;
    staleLine.insertionPreview = tool.score.notations.last;
    final oldAnchor = tool.score.notations.length - 1;
    document.updateSource('%%\nA(c)B(d)');
    await tester.pumpAndSettle();

    final currentLine = tool.renderObject.continuationLine!;
    expect(currentLine, isNot(same(staleLine)));
    expect(currentLine.insertionPreview, isNull);
    expect(tool.score.notations.length - 1, greaterThan(oldAnchor));

    final localPosition = Offset(
      currentLine.staffRight - 1,
      currentLine.bounds.y - tool.chantContext.staffInterval * 4,
    );
    final target = tool
        .hitTestAt(tool.renderObject.localToGlobal(localPosition))
        .map((hit) => hit.element)
        .whereType<ChantAppendTarget>()
        .single;
    expect(target.notationIndex, tool.score.notations.length - 1);
  });
}
