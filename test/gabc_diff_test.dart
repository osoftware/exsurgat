import 'package:exsurgat/src/ast.dart';
import 'package:exsurgat/src/chant_context.dart';
import 'package:exsurgat/src/elements/notation/neumes/neume.dart';
import 'package:exsurgat/src/gabc.dart';
import 'package:flutter_test/flutter_test.dart';

List<Object?> _textSnapshot(dynamic text) => [
  text.text,
  text.sourceIndex,
  text.sourceGabc,
];

List<Object?> _snapshot(List<Word> words) => [
  for (final word in words)
    [
      word.source,
      word.sourceIndex,
      [
        for (final syllable in word.syllables)
          [syllable.rawLyrics, syllable.sourceIndex],
      ],
      [
        for (final notation in word.notations)
          [
            notation.runtimeType.toString(),
            notation.sourceIndex,
            [for (final lyric in notation.lyrics) _textSnapshot(lyric)],
            [for (final text in notation.alText) _textSnapshot(text)],
            [for (final text in notation.translationText) _textSnapshot(text)],
            if (notation case Neume(:final notes))
              [
                for (final note in notes)
                  [
                    note.sourceGabc,
                    note.sourceIndex,
                    note.choralSign?.sourceIndex,
                    note.alText?.sourceIndex,
                    [for (final mora in note.morae) mora.sourceIndex],
                    [for (final episema in note.episemata) episema.sourceIndex],
                  ],
              ],
          ],
      ],
    ],
];

void _expectValidDiff(List<Word> before, List<String> after) {
  final diff = Gabc.diffDescriptorsAndNewWords(before, after);
  final rebuiltBefore = <String>[];
  final rebuiltAfter = <String>[];
  DiffType? previousType;

  for (final chunk in diff) {
    expect(chunk.values, isNotEmpty);
    expect(chunk.code, isNot(previousType));
    previousType = chunk.code;

    if (chunk.code != .insert) {
      rebuiltBefore.addAll([
        for (final value in chunk.values)
          value is Word ? value.source : value as String,
      ]);
    }
    if (chunk.code != .delete) {
      rebuiltAfter.addAll(chunk.values.cast<String>());
    }
  }

  expect(rebuiltBefore, [for (final word in before) word.source]);
  expect(rebuiltAfter, after);
}

void main() {
  group('GABC diff optimization', () {
    test('diff remains valid with repeated words and shared suffixes', () {
      const source = '(c3) Ky(f) ri(gh) e(h.) Ky(f) ri(gh) e(h.) Ky(f)';
      const updated = '(c3) Ky(f) ri(gh) e(h.) (,) Ky(f) ri(gh) e(h.) Ky(f)';
      final before = Gabc.fromSource(ChantContext(), source);
      final after = Gabc.splitWords(updated);

      _expectValidDiff(before, after);
    });

    test('incremental parse keeps every source index equal to fresh parse', () {
      const header = 'mode:5\n%%\n';
      final sources = [
        '$header(c3) Ky(f) ri(gh) e(h.) Ky(f) ri(gh) e(h.) '
            'B(d[cs:s][alt:t]) C(e[xx](f))',
        '$header(c3) Ky(f) ri(gh) e(h.) (,) Ky(f) ri(gh) e(h.) '
            'B(d[cs:s][alt:t]) C(e[xx](f))',
        '$header(c3) Ky(g) ri(gh) e(h.) (,) Ky(f) ri(gh) e(h.) '
            'B(d[cs:s][alt:t]) C(e[xx](f))',
        'mode:5\nname:longer header\n%%\n(c3) Ky(g) ri(gh) e(h.) '
            '(,) Ky(f) ri(gh) e(h.) C(e[xx](f))',
        '$header(c3) Ky(g) ri(gh) e(h.) Ky(f) ri(gh) e(h.) '
            'C(e[xx](f))',
      ];

      final ctxt = ChantContext();
      var source = sources.first;
      final mappings = Gabc.fromSource(ctxt, source);
      for (final updatedSource in sources.skip(1)) {
        Gabc.updateAstFromSource(ctxt, mappings, updatedSource);
        final fresh = Gabc.fromSource(ChantContext(), updatedSource);
        expect(
          _snapshot(mappings),
          _snapshot(fresh),
          reason: 'sourceIndex mismatch after update: $updatedSource',
        );
        source = updatedSource;
      }

      expect(source, sources.last);
    });

    test('reproducible edits with repeated words match fresh parses', () {
      const header = 'mode:5\n%%\n';
      const vocabulary = [
        'Ky(f)',
        'ri(gh)',
        'e(h.)',
        '(,)',
        '*(:)',
        'Ps.(::)',
        'Ky(f)',
        'ri(gh)',
      ];
      var seed = 140410;
      int random(int limit) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        return seed % limit;
      }

      var tokens = <String>['(c3)', ...vocabulary, ...vocabulary];
      String sourceFor(List<String> value) => '$header${value.join(' ')}';

      final ctxt = ChantContext();
      var source = sourceFor(tokens);
      final mappings = Gabc.fromSource(ctxt, source);
      for (var trial = 0; trial < 120; trial++) {
        final position = 1 + random(tokens.length);
        switch (random(3)) {
          case 0:
            tokens.insert(position, vocabulary[random(vocabulary.length)]);
            break;
          case 1:
            if (tokens.length > 3 && position < tokens.length) {
              tokens.removeAt(position);
            }
            break;
          default:
            if (position < tokens.length) {
              tokens[position] = vocabulary[random(vocabulary.length)];
            }
            break;
        }

        final updatedSource = sourceFor(tokens);
        _expectValidDiff(
          mappings,
          Gabc.splitWords(updatedSource.substring(header.length)),
        );
        Gabc.updateAstFromSource(ctxt, mappings, updatedSource);
        final fresh = Gabc.fromSource(ChantContext(), updatedSource);
        expect(
          _snapshot(mappings),
          _snapshot(fresh),
          reason: 'sourceIndex mismatch on deterministic edit $trial',
        );
        source = updatedSource;
      }

      expect(source, isNotEmpty);
    });
  });
}
