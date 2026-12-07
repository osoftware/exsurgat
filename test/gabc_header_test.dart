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
}
