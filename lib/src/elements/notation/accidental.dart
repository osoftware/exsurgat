import '../../chant_context.dart';
import '../../core.dart';
import '../../glyphs.dart';
import '../visualizers/glyph_visualizer.dart';
import 'chant_notation_element.dart';

enum AccidentalType {
  flat(-1),
  natural(0),
  sharp(1);

  final int value;

  const AccidentalType(this.value);
}

class Accidental extends ChantNotationElement {
  int staffPosition;
  AccidentalType accidentalType;
  final bool soft;
  bool hidden = false;
  Pitch? pitch;

  Accidental({
    required this.staffPosition,
    required this.accidentalType,
    this.soft = false,
  }) {
    keepWithNext = true;
  }

  /// Returns gabc source code that, when parsed, produces an equivalent
  /// [Accidental].
  @override
  String toGabcString() {
    final heightLetter = String.fromCharCode(
      'c'.codeUnitAt(0) + staffPosition.clamp(-2, 10),
    );
    return '$heightLetter${switch ((soft, accidentalType)) {
      (true, AccidentalType.flat) => 'X',
      (true, AccidentalType.sharp) => '##',
      (true, AccidentalType.natural) => 'Y',
      (false, AccidentalType.flat) => 'x',
      (false, AccidentalType.sharp) => '#',
      (false, AccidentalType.natural) => 'y',
    }}';
  }

  @override
  void performLayout(ChantContext ctxt) {
    super.performLayout(ctxt);

    if (hidden) {
      calculatedTrailingSpace = 0;
      bounds = Rect.fromXYWH(
        0,
        ctxt.calculateHeightFromStaffPosition(staffPosition),
        0,
        0,
      );
    } else {
      addVisualizer(createGlyphVisualizer(ctxt));
    }

    finishLayout(ctxt);
  }

  void setHidden(ChantContext ctxt, bool value) {
    if (hidden == value) return;
    hidden = value;
    performLayout(ctxt);
  }

  GlyphVisualizer createGlyphVisualizer(ChantContext ctxt) =>
      GlyphVisualizer(ctxt, switch (accidentalType) {
        AccidentalType.natural => GlyphCode.natural,
        AccidentalType.sharp => GlyphCode.sharp,
        AccidentalType.flat => GlyphCode.flat,
      }, this)..setStaffPosition(ctxt, staffPosition);
}
