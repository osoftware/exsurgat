import 'package:exsurgat/internals.dart';
import 'package:exsurgat/src/chant_document.dart';
import 'package:exsurgat/src/elements/visualizers/virga_line_visualizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reverse virga modifier moves its line to the left', () {
    final document = ChantDocument.fromSource('%%\n(c4) a(gv) b(gV)');
    document.score.performLayout(document.ctxt);
    final virgas = document.score.notations.whereType<Virga>().toList();

    expect(virgas, hasLength(2));
    final forward = virgas[0];
    final reverse = virgas[1];
    final forwardLine = forward.visualizers
        .whereType<VirgaLineVisualizer>()
        .single;
    final reverseLine = reverse.visualizers
        .whereType<VirgaLineVisualizer>()
        .single;

    expect(
      reverse.notes.single.shapeModifiers & NoteShapeModifiers.reverse.value,
      NoteShapeModifiers.reverse.value,
    );
    expect(forwardLine.bounds.x, greaterThan(0));
    expect(reverseLine.bounds.x, 0);
  });
}
