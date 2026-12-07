import 'package:exsurgat/exsurgat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Chant language resolution', () {
    final aliases = <String, Type>{
      'Latin': Latin,
      'English': English,
      'english': English,
      'en': English,
      'Spanish': Spanish,
      'spanish': Spanish,
      'spa': Spanish,
      'es': Spanish,
      'Polish': Polish,
      'polish': Polish,
      'pol': Polish,
      'pl': Polish,
      'Slavic': ChurchSlavonic,
      'Church Slavic': ChurchSlavonic,
      'Church Slavonic': ChurchSlavonic,
      'Old Church Slavonic': ChurchSlavonic,
      'Old Slavonic': ChurchSlavonic,
      'chu': ChurchSlavonic,
      'cu': ChurchSlavonic,
    };

    test('resolves every alias case-insensitively and trims whitespace', () {
      for (final entry in aliases.entries) {
        expect(resolveLanguage(entry.key).runtimeType, entry.value);
        expect(
          resolveLanguage(' \t${entry.key.toUpperCase()} \n').runtimeType,
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('uses Latin for missing, empty, and unrecognized values', () {
      for (final value in <Object?>[null, '', ' \t ', 'Klingon']) {
        expect(resolveLanguage(value), isA<Latin>(), reason: '$value');
      }
    });
  });

  group('Document language', () {
    String source(String? language) =>
        '${language == null ? '' : 'language: $language\n'}%%\n(c3) Alleluia(g)';

    void layout(ChantDocument document) {
      document.score
        ..performLayout(document.ctxt)
        ..layoutChantLines(document.ctxt, 500);
    }

    test('uses and updates a supplied context from the header', () {
      final context = ChantContext()..defaultLanguage = const English();

      final document = ChantDocument.fromSource(source('pl'), context);

      expect(document.ctxt, same(context));
      expect(context.defaultLanguage, isA<Polish>());
    });

    test('uses Latin with no language header without adding one', () {
      final context = ChantContext()..defaultLanguage = const English();

      final document = ChantDocument.fromSource(source(null), context);

      expect(context.defaultLanguage, isA<Latin>());
      expect(document.toString(), isNot(contains('language:')));
    });

    test('preserves an unrecognized language header when serialized', () {
      final document = ChantDocument.fromSource(source('Klingon'));

      expect(document.ctxt.defaultLanguage, isA<Latin>());
      expect(document.toString(), contains('language: Klingon;'));
    });

    test('synchronizes direct score construction and header updates', () {
      final context = ChantContext();
      final header = GabcHeader.fromSource('language: en\n%%\n');
      final words = Gabc.fromSource(context, 'language: en\n%%\n(c3) A(g)');
      final score = ChantScore(ctxt: context, header: header, words: words);

      expect(context.defaultLanguage, isA<English>());
      score
        ..performLayout(context)
        ..layoutChantLines(context, 500);

      score.updateHeader(
        context,
        GabcHeader.fromSource('language: Old Church Slavonic\n%%\n'),
      );

      expect(context.defaultLanguage, isA<ChurchSlavonic>());
      expect(score.needsLayout, isTrue);
      expect(score.notations.every((notation) => notation.needsLayout), isTrue);
    });

    test('recalculates unchanged lyrics and lines when the header changes', () {
      final document = ChantDocument.fromSource(source('English'));
      layout(document);
      final initialLyric = document.score.notations
          .expand((notation) => notation.lyrics)
          .first;
      final englishWidth = initialLyric.vowelSegmentWidth;
      final initialEpoch = document.ctxt.layoutEpoch;

      document.updateSource(source('Polish'));

      expect(document.ctxt.defaultLanguage, isA<Polish>());
      expect(document.score.needsLayout, isTrue);
      expect(
        document.score.notations.every((notation) => notation.needsLayout),
        isTrue,
      );
      layout(document);

      final polishLyric = document.score.notations
          .expand((notation) => notation.lyrics)
          .first;
      expect(polishLyric.vowelSegmentWidth, isNot(englishWidth));
      expect(document.ctxt.layoutEpoch, greaterThan(initialEpoch));
      final polishEpoch = document.ctxt.layoutEpoch;
      final polishWidth = polishLyric.vowelSegmentWidth;

      document.updateSource(source('English'));
      expect(document.score.needsLayout, isTrue);
      layout(document);

      final restoredEnglishLyric = document.score.notations
          .expand((notation) => notation.lyrics)
          .first;
      expect(
        restoredEnglishLyric.vowelSegmentWidth,
        closeTo(englishWidth, 0.001),
      );
      expect(document.ctxt.layoutEpoch, greaterThan(polishEpoch));
      final englishEpoch = document.ctxt.layoutEpoch;

      document.updateSource(source('Klingon'));
      expect(document.ctxt.defaultLanguage, isA<Latin>());
      expect(document.score.needsLayout, isTrue);
      layout(document);
      final latinEpoch = document.ctxt.layoutEpoch;
      expect(latinEpoch, greaterThan(englishEpoch));

      document.updateSource(source('Polish'));
      expect(document.ctxt.defaultLanguage, isA<Polish>());
      expect(document.score.needsLayout, isTrue);
      layout(document);
      final restoredPolishLyric = document.score.notations
          .expand((notation) => notation.lyrics)
          .first;
      expect(
        restoredPolishLyric.vowelSegmentWidth,
        closeTo(polishWidth, 0.001),
      );
      final restoredPolishEpoch = document.ctxt.layoutEpoch;

      document.updateSource(source(null));
      expect(document.ctxt.defaultLanguage, isA<Latin>());
      expect(document.score.needsLayout, isTrue);
      layout(document);
      expect(document.ctxt.layoutEpoch, greaterThan(restoredPolishEpoch));
    });

    test('keeps a per-lyric language override when the header changes', () {
      final document = ChantDocument.fromSource(source('Polish'));
      final lyric = document.score.notations
          .expand((notation) => notation.lyrics)
          .first;
      lyric.language = const English();
      layout(document);
      final overriddenWidth = lyric.vowelSegmentWidth;

      document.updateSource(source('Latin'));
      layout(document);

      final updatedLyric = document.score.notations
          .expand((notation) => notation.lyrics)
          .first;
      expect(updatedLyric.language, isA<English>());
      expect(updatedLyric.vowelSegmentWidth, overriddenWidth);
    });
  });
}
