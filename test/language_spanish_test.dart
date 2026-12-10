import 'package:exsurgat/src/language.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Spanish', () {
    const language = Spanish();

    test('finds a non-exception u diphthong', () {
      final segment = language.findVowelSegment('cuidado', 0);

      expect(
        (segment.found, segment.startIndex, segment.length),
        (true, 1, 2),
      );
    });
  });
}
