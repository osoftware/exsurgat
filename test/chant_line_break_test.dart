import 'dart:ui' as ui;

import 'package:exsurgat/internals.dart';
import 'package:exsurgat/src/chant_context.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChantLineBreak', () {
    test('does not draw when unselected', () {
      final canvas = _RecordingCanvas();
      final context = ChantContext()..canvas = canvas;
      final lineBreak = ChantLineBreak(true)..performLayout(context);

      lineBreak.draw(context);

      expect(canvas.paths, isEmpty);
    });

    test('draws a dashed staff-height line when selected', () {
      final canvas = _RecordingCanvas();
      final context = ChantContext()..canvas = canvas;
      final lineBreak = ChantLineBreak(true)
        ..selected = true
        ..performLayout(context);

      lineBreak.draw(context);

      expect(canvas.paths, hasLength(1));
      final path = canvas.paths.single;
      final metrics = path.computeMetrics().toList();
      expect(path.getBounds().height, context.staffInterval * 8);
      expect(metrics.length, greaterThan(1));
      expect(canvas.paints.single.style, ui.PaintingStyle.stroke);
      expect(
        canvas.paints.single.color.toARGB32(),
        context.theme.selectionColor.toARGB32(),
      );
    });

    test('has divider-like horizontal padding and staff-height hit bounds', () {
      final context = ChantContext();
      final lineBreak = ChantLineBreak(true)..performLayout(context);
      final hitBounds = lineBreak.boundsForHitTest;
      final staffHeight = context.staffInterval * context.staffLineCount * 2;

      expect(hitBounds.x, lineBreak.bounds.x - 2);
      expect(hitBounds.width, lineBreak.bounds.width + 4);
      expect(hitBounds.y, -staffHeight);
      expect(hitBounds.height, staffHeight);
    });
  });
}

class _RecordingCanvas implements ui.Canvas {
  final List<ui.Path> paths = [];
  final List<ui.Paint> paints = [];

  @override
  void save() {}

  @override
  void translate(double dx, double dy) {}

  @override
  void restore() {}

  @override
  void drawPath(ui.Path path, ui.Paint paint) {
    paths.add(path);
    paints.add(paint);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
