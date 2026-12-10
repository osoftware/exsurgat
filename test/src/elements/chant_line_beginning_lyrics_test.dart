import 'dart:io';

import 'package:exsurgat/exsurgat.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  test('lyrics after a double bar survive a line break', () {
    final source = File('test/golden/cases/narrow/source.gabc')
        .readAsStringSync();
    final document = ChantDocument.fromSource(source);
    final score = document.score;
    score
      ..performLayout(document.ctxt)
      ..layoutChantLines(document.ctxt, 180);

    final repeated = score.lines
        .expand((line) => line.startingClef!.lyrics)
        .toList();
    expect(repeated, isNotEmpty);
    expect(repeated.every((lyric) => lyric.bounds.x.isFinite), isTrue);
    for (final line in score.lines) {
      expect(
        line.startingClef!.lyrics.every(
          (lyric) => identical(lyric.notation, line.startingClef),
        ),
        isTrue,
      );
    }
    final svg = score.createSvgNode(document.ctxt);
    for (final text in svg.findAllElements('text')) {
      expect(double.parse(text.getAttribute('y')!).isFinite, isTrue);
    }
    score.disposePictureCaches();
    document.dispose();
  });
}
