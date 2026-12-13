import 'package:exsurgat/exsurgat.dart';
import 'package:exsurgat/internals.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingTool extends Tool {
  final taps = <List<ChantHitTestTarget>>[];
  final hovers = <List<ChantHitTestTarget>>[];

  @override
  void handleTap(TapUpDetails details, List<ChantHitTestTarget> targets) {
    taps.add(targets);
  }

  @override
  void handleHover(PointerHoverEvent event, List<ChantHitTestTarget> targets) {
    hovers.add(targets);
  }
}

class _ContinuationTool extends _RecordingTool {
  _ContinuationTool({required this.wantsContinuation});

  @override
  final bool wantsContinuation;
}

class _LifecycleTool extends Tool {
  final attachedDocuments = <ChantDocument>[];
  final detachedDocuments = <ChantDocument>[];

  @override
  void handleAttach() => attachedDocuments.add(document);

  @override
  void handleDetach() => detachedDocuments.add(document);
}

class _AdditionalGestureTool extends _RecordingTool {
  int longPresses = 0;

  @override
  Map<Type, GestureRecognizerFactory> buildGestures() => {
    ...super.buildGestures(),
    LongPressGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(),
          (recognizer) => recognizer.onLongPress = () => longPresses++,
        ),
  };
}

class _ReplacementGestureTool extends _RecordingTool {
  int customTaps = 0;

  @override
  Map<Type, GestureRecognizerFactory> buildGestures() => {
    TapGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          () => TapGestureRecognizer(),
          (recognizer) => recognizer.onTap = () => customTaps++,
        ),
  };
}

void main() {
  Future<void> showScore(
    WidgetTester tester,
    ChantDocument document,
    Tool tool,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 600,
            height: 400,
            child: ChantScoreBody.editable(document: document, tool: tool),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Offset notePosition(Tool tool) {
    final neume = tool.score.notations.whereType<Neume>().first;
    final note = neume.notes.first;
    return tool.renderObject.localToGlobal(
      Offset(
        neume.line.bounds.x +
            neume.bounds.x +
            note.bounds.x +
            note.bounds.width / 2,
        neume.line.bounds.y + note.bounds.y + note.bounds.height / 2,
      ),
    );
  }

  Offset appendPosition(Tool tool) {
    final line = tool.score.lines.last;
    final lastNotation = tool.score.notations.last;
    return tool.renderObject.localToGlobal(
      Offset(
        line.bounds.x + lastNotation.bounds.right + 1,
        line.bounds.y + line.bounds.height / 2 - line.origin.y,
      ),
    );
  }

  testWidgets('continuation is disabled by default and scoped to each view', (
    tester,
  ) async {
    final document = ChantDocument.fromSource('mode:5\n%%\nA(c)');
    final enabled = _ContinuationTool(wantsContinuation: true);
    final disabled = _RecordingTool();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            SizedBox(
              width: 300,
              height: 400,
              child: ChantScoreBody.editable(
                key: const ValueKey('enabled'),
                document: document,
                tool: enabled,
              ),
            ),
            SizedBox(
              width: 300,
              height: 400,
              child: ChantScoreBody.editable(
                key: const ValueKey('disabled'),
                document: document,
                tool: disabled,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_RecordingTool().wantsContinuation, isFalse);
    final enabledTargets = enabled.hitTestAt(appendPosition(enabled));
    final disabledTargets = disabled.hitTestAt(appendPosition(disabled));
    expect(
      enabledTargets.map((target) => target.element),
      contains(isA<ChantAppendTarget>()),
    );
    expect(
      disabledTargets.map((target) => target.element),
      isNot(contains(isA<ChantAppendTarget>())),
    );
  });

  testWidgets('switching to a tool without continuation removes its target', (
    tester,
  ) async {
    final document = ChantDocument.fromSource('mode:5\n%%\nA(c)');
    final enabled = _ContinuationTool(wantsContinuation: true);
    await showScore(tester, document, enabled);

    expect(
      enabled
          .hitTestAt(appendPosition(enabled))
          .map((target) => target.element),
      contains(isA<ChantAppendTarget>()),
    );

    final disabled = _RecordingTool();
    await showScore(tester, document, disabled);
    expect(
      disabled
          .hitTestAt(appendPosition(disabled))
          .map((target) => target.element),
      isNot(contains(isA<ChantAppendTarget>())),
    );
  });

  testWidgets('base tool handles tap and hover with ordered targets', (
    tester,
  ) async {
    final document = ChantDocument.fromSource('mode:5\n%%\nA(c)');
    final tool = _RecordingTool();
    await showScore(tester, document, tool);
    final position = notePosition(tool);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: position);
    await mouse.moveTo(position);
    await tester.pump();
    expect(tool.hovers.last.first.element, isA<Note>());
    await tester.tapAt(position);
    await tester.pumpAndSettle();
    expect(tool.taps, hasLength(1));
    expect(tool.taps.single.first.element, isA<Note>());
    expect(tool.taps.single[1].element, isA<Neume>());
    await mouse.removePointer();
  });

  testWidgets('tool can add recognizers without losing default tap', (
    tester,
  ) async {
    final document = ChantDocument.fromSource('mode:5\n%%\nA(c)');
    final tool = _AdditionalGestureTool();
    await showScore(tester, document, tool);
    final position = notePosition(tool);
    await tester.tapAt(position);
    await tester.pumpAndSettle();
    expect(tool.taps, hasLength(1));
    await tester.longPressAt(position);
    await tester.pumpAndSettle();
    expect(tool.longPresses, 1);
    expect(tool.taps, hasLength(1));
  });

  testWidgets('tool can replace default tap recognizer', (tester) async {
    final document = ChantDocument.fromSource('mode:5\n%%\nA(c)');
    final tool = _ReplacementGestureTool();
    await showScore(tester, document, tool);
    await tester.tapAt(notePosition(tool));
    await tester.pumpAndSettle();
    expect(tool.customTaps, 1);
    expect(tool.taps, isEmpty);
  });

  testWidgets('switching away and back invalidates a pending tap', (
    tester,
  ) async {
    final document = ChantDocument.fromSource('mode:5\n%%\nA(c)');
    final first = _RecordingTool();
    final second = _RecordingTool();
    await showScore(tester, document, first);
    final position = notePosition(first);
    final gesture = await tester.startGesture(position);
    await showScore(tester, document, second);
    await showScore(tester, document, first);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(first.taps, isEmpty);
    expect(second.taps, isEmpty);
    await tester.tapAt(position);
    await tester.pumpAndSettle();
    expect(first.taps, hasLength(1));
  });

  testWidgets('detachment happens before a tool moves to another score', (
    tester,
  ) async {
    final first = ChantDocument.fromSource('%%\nA(c)');
    final second = ChantDocument.fromSource('%%\nB(d)');
    final tool = _LifecycleTool();
    await showScore(tester, first, tool);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            SizedBox(
              width: 300,
              height: 400,
              child: ChantScoreBody.editable(
                key: const ValueKey('first'),
                document: first,
                tool: tool,
              ),
            ),
            SizedBox(
              width: 300,
              height: 400,
              child: ChantScoreBody.editable(
                key: const ValueKey('second'),
                document: second,
                tool: tool,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tool.attachedDocuments.last, same(second));
    expect(tool.detachedDocuments.last, same(first));
    expect(tool.document, same(second));
    await tester.pumpWidget(const SizedBox());
    expect(tool.detachedDocuments.last, same(second));
    expect(tool.attached, isFalse);
  });
}
