import 'dart:ui' show Offset;

import '../../chant_context.dart';
import '../../core.dart';
import '../../drawing.dart';
import 'chant_notation_element.dart';

class ChantLineBreak extends ChantNotationElement {
  bool justify;

  late double _staffTop;
  late double _staffBottom;

  ChantLineBreak(this.justify);

  @override
  void performLayout(ChantContext ctxt) {
    _staffTop = ctxt.calculateHeightFromStaffPosition(ctxt.staffLineCount * 2);
    _staffBottom = ctxt.calculateHeightFromStaffPosition(0);
    bounds = Rect.fromXYWH(0, 0, 0, 0);
  }

  @override
  Rect get boundsForHitTest => Rect(
    x: super.boundsForHitTest.x - 2,
    y: _staffTop - origin.y,
    width: super.boundsForHitTest.width + 4,
    height: _staffBottom - _staffTop,
  );

  @override
  void draw(ChantContext ctxt) {
    if (!selected && highlight == null) return;

    ctxt.canvas
      ..save()
      ..translate(bounds.x, 0)
      ..drawDashedLine(
        from: Offset(0, _staffTop),
        to: Offset(0, _staffBottom),
        strokeWidth: 1,
        color: highlight ?? ctxt.theme.selectionColor,
        dashPattern: [4, 4],
      )
      ..restore();
  }

  ChantLineBreak clone() => ChantLineBreak(justify);
}
