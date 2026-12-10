import 'package:exsurgat/src/chant_context.dart';
import 'package:exsurgat/src/elements/notation/chant_notation_element.dart';
import 'package:exsurgat/src/elements/notation/text_only.dart';
import 'package:exsurgat/src/elements/text/lyric.dart';
import 'package:exsurgat/src/gabc.dart';
import 'package:flutter_test/flutter_test.dart';

List<ChantNotationElement> parseNotations(String source) => Gabc.fromSource(
  ChantContext(),
  source,
).expand((word) => word.notations).toList();

void main() {
  group('Gregorio lyric controls', () {
    test('control tags are not included in lyric text', () {
      final lyrics = parseNotations(
        '(c4) <clear>Ky<pr:0.5>ri<eu>e</eu><nlba>son</nlba>(g)',
      ).expand((notation) => notation.lyrics);

      expect(lyrics.map((lyric) => lyric.originalText).join(), 'Kyrieson');
    });

    test('marks area boundaries on the syllable notations', () {
      final notations = parseNotations('(c4) <eu>Ky(f)ri(g)</eu> son(h)')
          .where((notation) => notation.lyrics.isNotEmpty)
          .toList();

      expect(notations[0].euouae?.start, isTrue);
      expect(notations[0].euouae?.end, isNull);
      expect(notations[1].euouae?.start, isNull);
      expect(notations[1].euouae?.end, isTrue);
      expect(notations[2].euouae, isNull);
    });

    test('marks a one-notation area at both boundaries', () {
      final notation = parseNotations('(c4) <nlba>Ky</nlba>(f)')
          .singleWhere((notation) => notation.lyrics.isNotEmpty);

      expect(notation.noLineBreak?.start, isTrue);
      expect(notation.noLineBreak?.end, isTrue);
    });

    test('keeps closing area tags with the word they end', () {
      final words = Gabc.fromSource(
        ChantContext(),
        '(c4) <nlba>Ky(f)ri(g)</nlba> Chri(h)ste(g)',
      );
      final lyrics = words
          .expand((word) => word.notations)
          .where((notation) => notation.lyrics.isNotEmpty)
          .toList();

      expect(lyrics[1].noLineBreak?.end, isTrue);
      expect(lyrics[1].lyrics.single.lyricType, LyricType.endingSyllable);
      expect(lyrics[2].lyrics.single.lyricType, LyricType.beginningSyllable);
      expect(
        words.expand((word) => word.notations).whereType<TextOnly>(),
        isEmpty,
      );
    });

    test('records clear and protrusion metadata', () {
      final lyrics = parseNotations(
        '(c4) <clear>Ky<pr:0.5>ri(g) a<clear/>b< pr : .25 />c(h)',
      ).expand((notation) => notation.lyrics).toList();

      expect(lyrics.map((lyric) => lyric.originalText), ['Kyri', 'abc']);
      expect(lyrics.map((lyric) => lyric.clear), [true, true]);
      expect(lyrics[0].sourceIndex, 12);
      expect(lyrics[0].protrusion?.factor, 0.5);
      expect(lyrics[0].protrusion?.textIndex, 2);
      expect(lyrics[1].protrusion?.factor, 0.25);
      expect(lyrics[1].protrusion?.textIndex, 2);
    });

    test('only the first protrusion tag is used', () {
      final lyric = parseNotations('(c4) a<pr:0.25>b<pr:0.5>c(g)')
          .expand((notation) => notation.lyrics)
          .single;

      expect(lyric.originalText, 'abc');
      expect(lyric.protrusion?.factor, 0.25);
      expect(lyric.protrusion?.textIndex, 1);
    });

    test('uses the default factor for self-closing protrusion tags', () {
      final lyric = parseNotations('(c4) a<pr/>b(g)')
          .expand((notation) => notation.lyrics)
          .single;

      expect(lyric.protrusion?.factor, isNull);
      expect(lyric.protrusion?.textIndex, 1);
    });

    test('adjusts protrusion indices after lyric centering braces', () {
      final lyric = parseNotations('(c4) f{i}re<pr>(g)')
          .expand((notation) => notation.lyrics)
          .single;

      expect(lyric.originalText, 'fire');
      expect(lyric.centerStartIndex, 1);
      expect(lyric.centerLength, 1);
      expect(lyric.protrusion?.textIndex, 4);
    });

    test('control-only syllables do not create lyrics', () {
      final notations = parseNotations(
        '(c4) a(f) <clear>(g) <pr>(h) <eu>(i) b</eu>(j)',
      );
      final lyrics = notations.expand((notation) => notation.lyrics);

      expect(lyrics.map((lyric) => lyric.originalText), ['a', 'b']);
      expect(
        notations.where((notation) => notation.euouae?.start == true),
        hasLength(1),
      );
      expect(
        notations.where((notation) => notation.euouae?.end == true),
        hasLength(1),
      );
    });
  });
}
