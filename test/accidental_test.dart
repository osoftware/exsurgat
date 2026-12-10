import 'package:exsurgat/internals.dart';
import 'package:exsurgat/src/chant_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Accidental', () {
    test('toGabcString emits the bare atom for every kind', () {
      expect(
        Accidental(staffPosition: 4, accidentalType: .flat).toGabcString(),
        'gx',
      );
      expect(
        Accidental(staffPosition: 4, accidentalType: .sharp).toGabcString(),
        'g#',
      );
      expect(
        Accidental(staffPosition: 4, accidentalType: .natural).toGabcString(),
        'gy',
      );
    });

    test('soft accidentals round-trip using Gregorio notation', () {
      expect(
        Accidental(
          staffPosition: 4,
          accidentalType: .flat,
          soft: true,
        ).toGabcString(),
        'gX',
      );
      expect(
        Accidental(
          staffPosition: 4,
          accidentalType: .sharp,
          soft: true,
        ).toGabcString(),
        'g##',
      );
      expect(
        Accidental(
          staffPosition: 4,
          accidentalType: .natural,
          soft: true,
        ).toGabcString(),
        'gY',
      );

      final document = ChantDocument.fromSource(
        'mode:5\n%%\n(c3) a(gXg) b(d##d) c(gYg)',
      );
      final accidentals = document.score.notes.whereType<Accidental>().toList();
      expect(accidentals.map((accidental) => accidental.soft), [
        true,
        true,
        true,
      ]);
      expect(accidentals.map((accidental) => accidental.accidentalType), [
        AccidentalType.flat,
        AccidentalType.sharp,
        AccidentalType.natural,
      ]);
      expect(accidentals.map((accidental) => accidental.toGabcString()), [
        'gX',
        'd##',
        'gY',
      ]);
    });

    test('soft accidental modifiers alter sung pitch', () {
      final document = ChantDocument.fromSource('mode:5\n%%\n(c3) a(gXgggYgg)');
      final notes = document.score.notes.whereType<Note>().toList();

      expect(notes.map((note) => note.pitch!.step), [
        Step.te,
        Step.te,
        Step.ti,
        Step.ti,
      ]);
    });

    test('soft accidentals print once per staff position on each line', () {
      final document = ChantDocument.fromSource(
        'mode:5\n%%\n(c3) a(gXg) b(gXg) c(gXg) d(gXg)',
      );

      void layout(double width) {
        document.score
          ..performLayout(document.ctxt)
          ..layoutChantLines(document.ctxt, width);
      }

      layout(1000);
      final wideLineAccidentals = document.score.notations
          .sublist(
            document.score.lines.single.notationsStartIndex,
            document.score.lines.single.notationsStartIndex +
                document.score.lines.single.numNotationsOnLine,
          )
          .whereType<Accidental>()
          .toList();
      expect(wideLineAccidentals.map((accidental) => accidental.hidden), [
        false,
        true,
        true,
        true,
      ]);
      expect(wideLineAccidentals.first.visualizers, isNotEmpty);
      for (final accidental in wideLineAccidentals.skip(1)) {
        expect(accidental.bounds.width, 0);
        expect(accidental.calculatedTrailingSpace, 0);
        expect(accidental.visualizers, isEmpty);
        final index = document.score.notations.indexOf(accidental);
        expect(
          accidental.bounds.x,
          document.score.notations[index + 1].bounds.x,
        );
      }

      layout(120);
      expect(document.score.lines.length, greaterThan(1));
      for (final line in document.score.lines) {
        final accidentals = document.score.notations
            .sublist(
              line.notationsStartIndex,
              line.notationsStartIndex + line.numNotationsOnLine,
            )
            .whereType<Accidental>()
            .where((accidental) => accidental.soft)
            .toList();
        if (accidentals.isNotEmpty) {
          expect(accidentals.first.hidden, isFalse);
          expect(
            accidentals.skip(1).every((accidental) => accidental.hidden),
            isTrue,
          );
        }
      }
    });

    test('a printed soft accidental lays out like its hard equivalent', () {
      ChantDocument layout(String source) {
        final document = ChantDocument.fromSource('mode:5\n%%\n$source');
        document.score
          ..performLayout(document.ctxt)
          ..layoutChantLines(document.ctxt, 1000);
        return document;
      }

      final soft = layout('(c3) a(gXg)');
      final hard = layout('(c3) a(gxg)');
      final softAccidental = soft.score.notations
          .whereType<Accidental>()
          .single;
      final hardAccidental = hard.score.notations
          .whereType<Accidental>()
          .single;

      expect(softAccidental.hidden, isFalse);
      expect(softAccidental.bounds.width, hardAccidental.bounds.width);
      expect(softAccidental.bounds.x, hardAccidental.bounds.x);
      expect(
        soft.score.notations.whereType<Neume>().single.bounds.x,
        hard.score.notations.whereType<Neume>().single.bounds.x,
      );
    });

    test('a hidden accidental adds no horizontal space', () {
      ChantDocument layout(String source) {
        final document = ChantDocument.fromSource('mode:5\n%%\n$source');
        document.score
          ..performLayout(document.ctxt)
          ..layoutChantLines(document.ctxt, 1000);
        return document;
      }

      final withHidden = layout('(c3) a(gXg) b(gXg) c(g)');
      final without = layout('(c3) a(gXg) b(g) c(g)');

      expect(
        withHidden.score.notations.whereType<Neume>().last.bounds.x,
        closeTo(
          without.score.notations.whereType<Neume>().last.bounds.x,
          0.001,
        ),
      );
    });

    test('a hidden accidental splits a run of notes with ordinary spacing', () {
      ChantDocument layout(String source) {
        final document = ChantDocument.fromSource('mode:5\n%%\n$source');
        document.score
          ..performLayout(document.ctxt)
          ..layoutChantLines(document.ctxt, 1000);
        return document;
      }

      final withHidden = layout('(c3) a(gXg) b(hgXgh) c(f)');
      final without = layout('(c3) a(gXg) b(h/gh) c(f)');

      expect(
        withHidden.score.notations.whereType<Neume>().map(
          (neume) => neume.bounds.x,
        ),
        without.score.notations.whereType<Neume>().map(
          (neume) => neume.bounds.x,
        ),
      );
    });

    test('toGabcString round-trips through the parser', () {
      final source = 'mode:5\n%%\nGloria(c3) (ex~) (gx) (fy)';
      final document = ChantDocument.fromSource(source);
      final accidentals = document.score.notes.whereType<Accidental>().toList();
      expect(accidentals.length, 3);
      for (final accidental in accidentals) {
        expect(accidental.toGabcString(), isNot(contains('(')));
        final reparsed = ChantDocument.fromSource(
          'mode:5\n%%\nGloria(c3) (${accidental.toGabcString()})',
        );
        final roundTripped = reparsed.score.notes.whereType<Accidental>().first;
        expect(roundTripped.staffPosition, accidental.staffPosition);
        expect(roundTripped.accidentalType, accidental.accidentalType);
      }
    });
  });
}
