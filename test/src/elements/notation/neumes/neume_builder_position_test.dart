import 'package:exsurgat/src/chant_context.dart';
import 'package:exsurgat/src/core.dart';
import 'package:exsurgat/src/elements/notation/neumes/neume.dart';
import 'package:exsurgat/src/elements/notation/neumes/neume_builder.dart';
import 'package:exsurgat/src/elements/notation/neumes/note.dart';
import 'package:exsurgat/src/elements/visualizers/neume_line_visualizer.dart';
import 'package:exsurgat/src/glyphs.dart';
import 'package:flutter_test/flutter_test.dart';

Note noteAt(int position) => Note()..staffPosition = position;

void main() {
  group('neume builder visualizer bounds', () {
    test('connecting line contributes its positioned bounds', () {
      final ctxt = ChantContext();
      final first = noteAt(2);
      final second = noteAt(5);
      final neume = Neume([first, second])..bounds = const Rect();
      final builder = NeumeBuilder(ctxt, neume, x: 100)
        ..lineFrom(first)
        ..noteAt(second, GlyphCode.punctumQuadratum);
      final line = neume.visualizers.whereType<NeumeLineVisualizer>().single;

      expect(line.bounds.x, greaterThan(0));
      expect(neume.bounds.x, line.bounds.x);
      expect(builder.lastNote, same(second));
    });

    test('ending line is added once with its positioned bounds', () {
      final ctxt = ChantContext();
      final first = noteAt(5);
      final second = noteAt(2);
      final neume = Neume([first, second])..bounds = const Rect();
      final builder = NeumeBuilder(ctxt, neume, x: 100)..lastNote = first;

      builder.withLineEndingAt(second);
      final line = neume.visualizers.whereType<NeumeLineVisualizer>().single;

      expect(line.bounds.x, greaterThan(0));
      expect(neume.bounds.x, line.bounds.x);
      expect(builder.lastNote, same(second));
    });

    test('inclinata stems contribute their positioned bounds', () {
      final ctxt = ChantContext();
      final first = noteAt(5)..inclinataFlags = 1;
      final second = noteAt(3);
      final neume = Neume([first, second])..bounds = const Rect();

      NeumeBuilder(ctxt, neume, x: 100).withInclinata([first, second]);
      final stems = neume.visualizers.whereType<NeumeLineVisualizer>().toList();

      expect(stems, hasLength(1));
      expect(stems.single.bounds.x, greaterThan(first.bounds.x));
      final expectedBounds = neume.visualizers
          .where((visualizer) => !visualizer.ignoreBounds)
          .map((visualizer) => visualizer.bounds)
          .reduce((left, right) => left + right);
      expect(neume.bounds, expectedBounds);
    });
  });
}
