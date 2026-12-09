import 'package:exsurgat/src/chant_context.dart';
import 'package:exsurgat/src/elements/notation/neumes/neume.dart';
import 'package:exsurgat/src/elements/notation/neumes/neume_builder.dart';
import 'package:exsurgat/src/elements/notation/neumes/note.dart';
import 'package:exsurgat/src/elements/visualizers/neume_line_visualizer.dart';
import 'package:exsurgat/src/glyphs.dart';
import 'package:flutter_test/flutter_test.dart';

Note noteAt(int position) => Note()..staffPosition = position;

void main() {
  group('multiplier-aware neumes', () {
    for (final (multiplier, expected) in [
      (0.7, true),
      (1.0, false),
      (1.3, false),
    ]) {
      test('connecting lines at multiplier $multiplier', () {
        final ctxt = ChantContext()..setGlyphScaling(0.1, multiplier);
        final first = noteAt(2);
        final second = noteAt(3);
        final neume = Neume([first, second]);
        final builder = NeumeBuilder(ctxt, neume)
          ..noteAt(first, GlyphCode.punctumQuadratum)
          ..noteAt(second, GlyphCode.punctumQuadratum);
        expect(
          neume.visualizers.whereType<NeumeLineVisualizer>().isNotEmpty,
          expected,
        );

        final start = noteAt(3);
        final end = noteAt(1);
        neume
          ..addNote(start)
          ..addNote(end);
        final before = neume.visualizers
            .whereType<NeumeLineVisualizer>()
            .length;
        builder.withPorrectusSwash(start: start, end: end);
        final after = neume.visualizers.whereType<NeumeLineVisualizer>().length;
        expect(after - before, expected ? 1 : 0);
      });
    }

    test('withLineTo false suppresses multiplier line', () {
      final ctxt = ChantContext()..setGlyphScaling(0.1, 0.7);
      final first = noteAt(2);
      final second = noteAt(3);
      final neume = Neume([first, second]);
      NeumeBuilder(ctxt, neume)
        ..noteAt(first, GlyphCode.punctumQuadratum)
        ..noteAt(second, GlyphCode.punctumQuadratum, withLineTo: false);
      expect(neume.visualizers.whereType<NeumeLineVisualizer>(), isEmpty);
    });

    for (final (multiplier, long) in [
      (0.8, true),
      (0.85, true),
      (0.86, false),
      (1.0, false),
      (1.2, false),
    ]) {
      test('podatus threshold at $multiplier', () {
        final ctxt = ChantContext()..setGlyphScaling(0.1, multiplier);
        final lower = noteAt(2);
        final upper = noteAt(3);
        final neume = Neume([lower, upper]);
        NeumeBuilder(ctxt, neume).withPodatus(lower: lower, upper: upper);
        expect(
          lower.glyphVisualizer!.glyphCode,
          long ? GlyphCode.podatusLower : GlyphCode.podatusLowerShort,
        );
        expect(
          upper.glyphVisualizer!.glyphCode,
          long ? GlyphCode.podatusUpper : GlyphCode.podatusUpperShort,
        );
      });
    }
  });
}
