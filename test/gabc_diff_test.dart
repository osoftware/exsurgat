import 'dart:math';

import 'package:exsurgat/src/ast.dart';
import 'package:exsurgat/src/chant_context.dart';
import 'package:exsurgat/src/core.dart';
import 'package:exsurgat/src/elements/notation/accidental.dart';
import 'package:exsurgat/src/elements/notation/clefs/chi_rho_clef.dart';
import 'package:exsurgat/src/elements/notation/neumes/neume.dart';
import 'package:exsurgat/src/elements/notation/neumes/note.dart';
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
            notation.trailingSpace.runtimeType.toString(),
            notation.trailingSpace.toGabcString(),
            if (notation is Accidental) notation.pitch?.toInt(),
            [for (final lyric in notation.lyrics) _textSnapshot(lyric)],
            [for (final text in notation.alText) _textSnapshot(text)],
            [for (final text in notation.translationText) _textSnapshot(text)],
            if (notation case Neume(:final notes))
              [
                for (final note in notes)
                  [
                    note.sourceGabc,
                    note.sourceIndex,
                    note.pitch?.toInt(),
                    note.braceStart?.automatic,
                    note.braceEnd?.automatic,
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

List<int> _accidentalPitches(List<Word> words) => [
  for (final word in words)
    for (final notation in word.notations)
      if (notation is Accidental) notation.pitch!.toInt(),
];

void main() {
  group('GABC diff optimization', () {
    test('diff remains valid with repeated words and shared suffixes', () {
      const source = '(c3) Ky(f) ri(gh) e(h.) Ky(f) ri(gh) e(h.) Ky(f)';
      const updated = '(c3) Ky(f) ri(gh) e(h.) (,) Ky(f) ri(gh) e(h.) Ky(f)';
      final before = Gabc.fromSource(ChantContext(), source);
      final after = Gabc.splitWords(updated);

      _expectValidDiff(before, after);
    });

    test('0 and 9 note offsets retain the pitch of their line or space', () {
      const clefs = ['c1', 'c2', 'c4', 'f2', 'f3'];
      const letters = 'abcdefghijklm';

      for (final clef in clefs) {
        final source =
            '($clef) ${letters.split('').map((letter) {
              return 'a($letter) b(${letter}0) c(${letter}9)';
            }).join(' ')}';
        final words = Gabc.fromSource(ChantContext(), source);
        final notes = words
            .expand((word) => word.notations)
            .whereType<Neume>()
            .expand((neume) => neume.notes)
            .toList();

        expect(notes, hasLength(letters.length * 3), reason: clef);
        for (var i = 0; i < notes.length; i += 3) {
          final pitch = notes[i].pitch!;
          for (final nudgedNote in notes.skip(i + 1).take(2)) {
            expect(
              nudgedNote.pitch,
              isNotNull,
              reason: '$clef ${nudgedNote.sourceGabc}',
            );
            expect(nudgedNote.staffPositionOffset, 0, reason: clef);
            expect(
              [nudgedNote.pitch!.step, nudgedNote.pitch!.octave],
              [pitch.step, pitch.octave],
              reason: '$clef ${nudgedNote.sourceGabc}',
            );
          }
        }
      }
    });

    test('Chi-Rho clef maps staff positions to chromatic pitches', () {
      const expected = <(String, int)>[
        ('b', -9),
        ('d', -6),
        ('f', -3),
        ('f9', -2),
        ('g0', -2),
        ('g', -2),
        ('g9', -1),
        ('h0', -1),
        ('h', 0),
        ('h9', 1),
        ('i0', 1),
        ('i', 1),
        ('i9', 2),
        ('j0', 2),
        ('j', 3),
        ('j9', 4),
        ('k0', 4),
        ('k', 4),
        ('k9', 5),
        ('l0', 5),
        ('l', 6),
        ('m0', 7),
        ('m', 7),
        ('m9', 8),
      ];

      List<Note> parseNotes(String source) =>
          Gabc.fromSource(ChantContext(), source)
              .expand((word) => word.notations)
              .whereType<Neume>()
              .expand((neume) => neume.notes)
              .toList();

      final notes = parseNotes(
        '(xp3) ${expected.map((entry) => '(${entry.$1})').join(' ')}',
      );
      final halfStepsFromDo = [
        for (final note in notes)
          note.pitch!.toInt() - Pitch(Step.ut.value, 2).toInt(),
      ];
      expect(halfStepsFromDo, [for (final entry in expected) entry.$2]);
      expect(
        notes[expected.indexWhere((entry) => entry.$1 == 'i0')].pitch,
        Pitch(Step.du.value, 2),
      );
      expect(
        notes[expected.indexWhere((entry) => entry.$1 == 'g0')].pitch,
        Pitch(Step.te.value, 1),
      );

      for (final letter in 'acegikm'.split('')) {
        final spaceNotes = parseNotes(
          '(xp3) ($letter) (${letter}0) (${letter}9)',
        );
        expect(spaceNotes[0].staffPositionOffset, closeTo(-1 / 3, 1e-9));
        expect(spaceNotes[0].staffPosition, spaceNotes[1].staffPosition);
        expect(spaceNotes[0].pitch, spaceNotes[1].pitch);
        expect(spaceNotes[2].staffPositionOffset, closeTo(1 / 3, 1e-9));
        expect(spaceNotes[2].pitch, isNot(spaceNotes[0].pitch));
      }

      for (final clef in ['xp1', 'xp2', 'xp3', 'xp4', 'xp-2']) {
        final lineNotes = parseNotes('($clef) (d) (f) (h) (j) (l)');
        final clefLine = int.parse(clef.substring(clef.length - 1)) - 1;
        for (var i = 0; i < lineNotes.length; i++) {
          expect(
            lineNotes[i].pitch!.toInt() - Pitch(Step.ut.value, 2).toInt(),
            (i - clefLine) * 3,
            reason: '$clef ${lineNotes[i].sourceGabc}',
          );
        }
      }
    });

    test('Chi-Rho midpoint pitch conversion rounds down', () {
      final clef = ChiRhoClef(staffPosition: 0, octave: 2);
      final doPitch = Pitch(Step.ut.value, 2).toInt();

      expect(clef.pitchAtStaffPosition(1 / 3).toInt(), doPitch);
      expect(clef.pitchAtStaffPosition(-1 / 3).toInt(), doPitch - 1);
    });

    test('reparses retained notes when clef kind changes', () {
      final ctxt = ChantContext();
      final mappings = Gabc.fromSource(ctxt, '(xp3) a(k0) b(f)');
      final initialNote = mappings
          .expand((word) => word.notations)
          .whereType<Neume>()
          .expand((neume) => neume.notes)
          .first;
      expect(initialNote.pitch, Pitch(Step.mi.value, 2));

      Gabc.updateAstFromSource(ctxt, mappings, '(c4) a(k0) b(f)');
      final underDoClef = mappings
          .expand((word) => word.notations)
          .whereType<Neume>()
          .expand((neume) => neume.notes)
          .first;
      expect(underDoClef, isNot(same(initialNote)));
      expect(underDoClef.pitch, Pitch(Step.re.value, 2));
      expect(underDoClef.staffPositionOffset, 0);

      Gabc.updateAstFromSource(ctxt, mappings, '(xp3) a(k0) b(f)');
      final underChiRho = mappings
          .expand((word) => word.notations)
          .whereType<Neume>()
          .expand((neume) => neume.notes)
          .first;
      expect(underChiRho.pitch, Pitch(Step.mi.value, 2));
      expect(underChiRho.staffPositionOffset, closeTo(-1 / 3, 1e-9));
    });

    test('a kept g9 note is recalculated after a clef change', () {
      const beforeSource = '(c3) a(g9) b(f)';
      const updatedSource = '(c4) a(g9) b(f)';
      final ctxt = ChantContext();
      final mappings = Gabc.fromSource(ctxt, beforeSource);
      final note = mappings
          .expand((word) => word.notations)
          .whereType<Neume>()
          .expand((neume) => neume.notes)
          .firstWhere((note) => note.sourceGabc == 'g9');

      Gabc.updateAstFromSource(ctxt, mappings, updatedSource);

      final fresh = Gabc.fromSource(ChantContext(), updatedSource)
          .expand((word) => word.notations)
          .whereType<Neume>()
          .expand((neume) => neume.notes)
          .firstWhere((note) => note.sourceGabc == 'g9');
      expect(
        mappings
            .expand((word) => word.notations)
            .whereType<Neume>()
            .expand((neume) => neume.notes)
            .firstWhere((candidate) => candidate.sourceGabc == 'g9'),
        same(note),
      );
      expect(
        [note.pitch!.step, note.pitch!.octave],
        [fresh.pitch!.step, fresh.pitch!.octave],
      );
    });

    test('recomputes a kept accidental pitch after a clef change', () {
      const beforeSource = '(c4) x(f) a(ix) b(g)';
      const updatedSource = '(c4) x(f) (f3) a(ix) b(g)';
      final ctxt = ChantContext();
      final mappings = Gabc.fromSource(ctxt, beforeSource);

      Gabc.updateAstFromSource(ctxt, mappings, updatedSource);
      final fresh = Gabc.fromSource(ChantContext(), updatedSource);

      expect(_accidentalPitches(mappings), _accidentalPitches(fresh));
    });

    test('kept words replay clefs, accidentals and note offsets', () {
      final edits = [
        ['(f3) b(ixi) d(ix) e(h)', '(c4) b(ixi) d(ix) e(h)'],
        ['(c4) a(ix) (f3) b(i) z(g)', '(c4) a(i) (f3) b(i) z(g)'],
        ['(f3) (ix) (i) z(g)', '(f3) (i) z(g)'],
        ['(c4) x(f) a(e0f9) z(g)', '(f3) x(f) a(e0f9) z(g)'],
        ['(c4) a(f)', ''],
        ['(c4) a(f)', '(c4) a(f) b(g) '],
        ['(c4) a(f)', '(c4) a(f) b(g)'],
        ['(c4) a(f) ', '(c4) a(f) a(f) '],
        ['', '  '],
      ];
      for (final edit in edits) {
        final ctxt = ChantContext();
        final mappings = Gabc.fromSource(ctxt, edit[0]);
        Gabc.updateAstFromSource(ctxt, mappings, edit[1]);
        final fresh = Gabc.fromSource(ChantContext(), edit[1]);
        expect(_snapshot(mappings), _snapshot(fresh), reason: '$edit');
      }
    });

    test('fresh and incremental parses isolate accidental and brace state', () {
      final expected = _snapshot(Gabc.fromSource(ChantContext(), '(i)'));
      Gabc.fromSource(ChantContext(), '(ix)');
      expect(_snapshot(Gabc.fromSource(ChantContext(), '(i)')), expected);

      final noBrace = _snapshot(Gabc.fromSource(ChantContext(), 'a(f)'));
      Gabc.fromSource(ChantContext(), 'y(g[ub:0;4mm])');
      expect(_snapshot(Gabc.fromSource(ChantContext(), 'a(f)')), noBrace);
      Gabc.fromSource(ChantContext(), 'y(g[ub:0;4mm])');
      final mappings = Gabc.fromSource(ChantContext(), 'x(h)');
      Gabc.fromSource(ChantContext(), 'y(g[ub:0;4mm])');
      Gabc.updateAstFromSource(ChantContext(), mappings, 'a(f)');
      expect(_snapshot(mappings), noBrace);

      final kept = Gabc.fromSource(ChantContext(), '(i) z(g)');
      final keptNote = (kept.first.notations.first as Neume).notes.first;
      Gabc.fromSource(ChantContext(), '(ix) y(g[ub:0;4mm])');
      Gabc.updateAstFromSource(ChantContext(), kept, '(i) z(h)');
      expect((kept.first.notations.first as Neume).notes.first, same(keptNote));
      expect(
        _snapshot(kept),
        _snapshot(Gabc.fromSource(ChantContext(), '(i) z(h)')),
      );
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
        '(f3)',
        '(cb3)',
        'a(ix)',
        'd(ixi)',
        '(ixhi)',
        'e(hy)',
        'o(i#i)',
        'f(e0f9)',
        'q(f[ub:0;4mm])',
        'r(gh[ob:1;6mm])',
      ];
      final generator = Random(140410);
      int random(int limit) => generator.nextInt(limit);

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
