import '../../../chant_context.dart';
import '../../../core.dart';
import '../../../glyphs.dart';
import '../../visualizers/glyph_visualizer.dart';
import 'clef.dart';

class ChiRhoClef extends Clef {
  final bool sans;

  ChiRhoClef({
    required super.staffPosition,
    required super.octave,
    super.defaultAccidental,
    this.sans = false,
  }) {
    leadingSpace = 0;
  }

  @override
  int pitchToStaffPosition(Pitch pitch) {
    return (staffPositionForPitch(pitch) + 0.5).floor();
  }

  /// Returns exact fractional staff position for a chromatic pitch.
  double staffPositionForPitch(Pitch pitch) {
    final halfSteps = pitch.toInt() - Pitch(Step.ut.value, octave).toInt();
    return staffPosition + halfSteps * 2 / 3;
  }

  @override
  String toGabcString() => '(xp${sans ? '-' : ''}${(staffPosition + 1) ~/ 2})';

  @override
  Pitch staffPositionToPitch(int staffPosition) {
    return pitchAtStaffPosition(staffPosition.toDouble());
  }

  /// Converts a possibly nudged staff position to its nearest chromatic pitch.
  Pitch pitchAtStaffPosition(double staffPosition) {
    // Midpoints round toward the higher pitch, including below the clef line.
    final halfSteps = ((staffPosition - this.staffPosition) * 3 / 2 + 0.5)
        .floor();
    final octaveOffset = halfSteps ~/ 12;
    var step = halfSteps - octaveOffset * 12;

    if (activeAccidental?.staffPosition == staffPosition) {
      step += activeAccidental!.accidentalType.value;
    }

    return Pitch(step, octave + octaveOffset);
  }

  @override
  void performLayout(ChantContext ctxt) {
    super.performLayout(ctxt);

    addVisualizer(
      GlyphVisualizer(
        ctxt,
        sans ? GlyphCode.chiRhoClefSans : GlyphCode.chiRhoClef,
        this,
      )..setStaffPosition(ctxt, staffPosition),
    );

    finishLayout(ctxt);
  }

  @override
  ChiRhoClef clone() {
    if (model != null) return model!.clone() as ChiRhoClef;
    var clone = ChiRhoClef(
      staffPosition: staffPosition,
      octave: octave,
      defaultAccidental: defaultAccidental,
      sans: sans,
    );
    clone.leadingSpace = leadingSpace;
    clone.sourceGabc = sourceGabc;
    clone.sourceIndex = sourceIndex;
    clone.sourceLength = sourceLength;
    clone.elementIndex = elementIndex;
    clone.model = this;
    return clone;
  }
}
