import 'package:exsurgat/src/gabc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('setEntry preserves other annotation array entries', () {
    final header = GabcHeader.fromSource(
      'annotation: One\nannotation: Two\n%%\n',
    )..setEntry('annotation', 'New', 1);

    expect(header['annotationArray'], ['One', 'New']);
    expect(header['annotation'], 'One');
    expect(header.toString(), 'annotation: One;\nannotation: New;\n%%\n');
  });

  test('reads Gregorio multi-line header values', () {
    final header = GabcHeader.fromSource(
      'name: Kyrie;\n'
      'commentary: first line\n'
      'second line;;\n'
      'mode: 8;\n'
      '%%\n',
    );

    expect(header['commentary'], 'first line\nsecond line');
    expect(header['mode'], '8');
  });

  test('recognizes Gregorio header delimiters with multiple percent signs', () {
    const source = 'name: Kyrie;\n%%%\n(c4) Kyrie(f)';

    expect(GabcHeader.getLength(source), source.indexOf('(c4)'));
  });

  test('round-trips multi-line values using Gregorio terminator', () {
    const source = 'name: Kyrie;\ncommentary: first line\nsecond line;;\n%%\n';
    final header = GabcHeader.fromSource(source);

    expect(header.toString(), source);
  });
}
