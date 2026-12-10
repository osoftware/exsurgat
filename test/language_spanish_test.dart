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

    test('skips silent u before accented vowels', () {
      for (final syllable in ['qué', 'quí', 'gué', 'guí']) {
        final segment = language.findVowelSegment(syllable, 0);

        expect(
          (segment.found, segment.startIndex, segment.length),
          (true, 2, 1),
          reason: syllable,
        );
      }
    });

    test('finds the first vowel segment rather than the first vowel by list', () {
      final guerra = language.findVowelSegment('guerra', 0);
      final cantai = language.findVowelSegment('cantai', 0);

      expect(
        (guerra.found, guerra.startIndex, guerra.length),
        (true, 2, 1),
      );
      expect(
        (cantai.found, cantai.startIndex, cantai.length),
        (true, 1, 1),
      );
    });
  });
}
