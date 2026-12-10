import 'package:exsurgat/src/chant_document.dart';
import 'package:exsurgat/src/elements/notation/neumes/neume.dart';
import 'package:exsurgat/src/elements/notation/neumes/pes_quassus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('adds the pes quassus line visualizer only once', () {
    final document = ChantDocument.fromSource('%%\n(c4) A(goi)');
    document.score.performLayout(document.ctxt);

    final neume = document.score.notations.whereType<Neume>().single;
    expect(neume, isA<PesQuassus>());
    expect(neume.visualizers.toSet(), hasLength(neume.visualizers.length));
  });
}
