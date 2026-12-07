import 'package:exsurgat/src/language.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Church Slavonic', () {
    final language = ChurchSlavonic();

    test('syllabifies words using Croatian consonant clusters', () {
      expect(language.syllabifyWord('Gospodi'), ['Go', 'spo', 'di']);
      expect(language.syllabifyWord('člověk'), ['člo', 'věk']);
    });

    test('uses jat as a vowel and preserves source casing', () {
      expect(language.syllabifyWord('blagoslověn'), [
        'bla',
        'go',
        'slo',
        'věn',
      ]);
      final segment = language.findVowelSegment('ČLOVĚK', 3);
      expect((segment.found, segment.startIndex, segment.length), (true, 4, 1));
    });

    test('finds the next vowel outside ignored spans', () {
      final segment = language.findVowelSegment('slovo', 0, [
        {'index': 2, 'endIndex': 3},
      ]);
      expect((segment.found, segment.startIndex, segment.length), (true, 4, 1));
    });
  });
}
