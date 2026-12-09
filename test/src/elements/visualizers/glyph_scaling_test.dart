import 'dart:ui' as ui;

import 'package:exsurgat/exsurgat.dart' show ChantDocument;
import 'package:exsurgat/src/chant_context.dart';
import 'package:exsurgat/src/elements/notation/neumes/neume.dart';
import 'package:exsurgat/src/elements/notation/neumes/note.dart';
import 'package:exsurgat/src/elements/notation/neumes/porrectus.dart';
import 'package:exsurgat/src/glyphs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

Note glyphNote(ChantContext ctxt, GlyphCode code) {
  final note = Note()..staffPosition = 2;
  Neume([note, Note()..staffPosition = 1]);
  note.setGlyph(ctxt, code);
  return note;
}

Future<ui.Rect> paintedBounds(ChantContext ctxt, Note note) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..translate(30, 120);
  ctxt.attachCanvas(canvas);
  note.draw(ctxt);
  final picture = recorder.endRecording();
  final image = await picture.toImage(300, 180);
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  var left = 300, right = -1, top = 180, bottom = -1;
  for (var y = 0; y < 180; y++) {
    for (var x = 0; x < 300; x++) {
      if (data.getUint8((y * 300 + x) * 4 + 3) == 0) continue;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
  }
  image.dispose();
  picture.dispose();
  expect(right, greaterThanOrEqualTo(left));
  return ui.Rect.fromLTRB(
    left.toDouble(),
    top.toDouble(),
    (right + 1).toDouble(),
    (bottom + 1).toDouble(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Porrectus independent scaling', () {
    for (final code in [
      GlyphCode.porrectus1,
      GlyphCode.porrectus2,
      GlyphCode.porrectus3,
      GlyphCode.porrectus4,
    ]) {
      for (final multiplier in [0.7, 1.0, 1.4]) {
        test('$code geometry and SVG at $multiplier', () {
          final ctxt = ChantContext()..setGlyphScaling(0.1, multiplier);
          final note = glyphNote(ctxt, code);
          final visualizer = note.glyphVisualizer!;
          final glyph = glyphs[code]!;
          expect(
            note.bounds.width,
            closeTo(glyph.bounds.width * 0.1 * multiplier, 0.00001),
          );
          expect(
            note.bounds.height,
            closeTo(glyph.bounds.height * 0.1, 0.00001),
          );
          expect(note.origin.y, closeTo(glyph.origin.y * 0.1, 0.00001));
          final anchor = note.bounds.y + note.origin.y;

          for (final scaleDefs in [true, false]) {
            ctxt.setScaleDefs(scaleDefs);
            final xml = note.createSvgNode(ctxt);
            final tree = note.createSvgTree(ctxt);
            final scaleY = scaleDefs ? 1 / multiplier : 0.1;
            final expectedTransform = scaleDefs
                ? 'scale(1,$scaleY)'
                : 'scale(${ctxt.glyphScaling},$scaleY)';
            expect(xml.getAttribute('transform'), expectedTransform);
            expect(tree.props['transform'], expectedTransform);
            expect(
              double.parse(xml.getAttribute('y')!) * scaleY,
              closeTo(anchor, 0.00001),
            );
            expect((tree.props['y'] as num) * scaleY, closeTo(anchor, 0.00001));
            expect(
              visualizer.bounds.height,
              closeTo(glyph.bounds.height * 0.1, 0.00001),
            );
          }
        });
      }
    }

    test(
      'canvas keeps swash height and baseline while width changes',
      () async {
        final normal = ChantContext()..setGlyphScaling(0.1);
        final reduced = ChantContext()..setGlyphScaling(0.1, 0.7);
        final normalBounds = await paintedBounds(
          normal,
          glyphNote(normal, GlyphCode.porrectus2),
        );
        final reducedBounds = await paintedBounds(
          reduced,
          glyphNote(reduced, GlyphCode.porrectus2),
        );
        expect(reducedBounds.top, closeTo(normalBounds.top, 1));
        expect(reducedBounds.bottom, closeTo(normalBounds.bottom, 1));
        expect(reducedBounds.width / normalBounds.width, closeTo(0.7, 0.03));

        final ordinaryNormal = await paintedBounds(
          normal,
          glyphNote(normal, GlyphCode.punctumQuadratum),
        );
        final ordinaryReduced = await paintedBounds(
          reduced,
          glyphNote(reduced, GlyphCode.punctumQuadratum),
        );
        expect(
          ordinaryReduced.height / ordinaryNormal.height,
          closeTo(0.7, 0.1),
        );
      },
    );

    test('definition caches survive scaling and mode changes', () {
      final ctxt = ChantContext()..setGlyphScaling(0.1);
      final note = glyphNote(ctxt, GlyphCode.porrectus2);
      note.setGlyph(ctxt, GlyphCode.punctumQuadratum);
      ctxt.setGlyphScaling(0.1, 0.7);
      for (final scaleDefs in [true, false, true]) {
        ctxt.setScaleDefs(scaleDefs);
        for (final code in [GlyphCode.porrectus2, GlyphCode.punctumQuadratum]) {
          final node = ctxt.defsNode.childElements.singleWhere(
            (e) => e.getAttribute('id') == code.code,
          );
          expect(
            node.getAttribute('transform'),
            scaleDefs ? 'scale(${ctxt.glyphScaling})' : isNull,
          );
          expect(ctxt.defs[code.code], contains('id="${code.code}"'));
          final tree = ctxt.makeDefs
              .map((make) => make())
              .singleWhere((e) => e.props['id'] == code.code);
          expect(
            tree.props['transform'],
            scaleDefs ? 'scale(${ctxt.glyphScaling})' : isNull,
          );
          expect(
            tree.children.first.props['d'],
            glyphs[code]!.paths.first.data,
          );
          expect(
            node.childElements.first.getAttribute('d'),
            glyphs[code]!.paths.first.data,
          );
        }
      }
    });

    test('score relayout refreshes glyphs, SVG definitions, and pictures', () {
      final doc = ChantDocument.fromSource('%%\nA(hgh)');
      final ctxt = doc.ctxt;
      final score = doc.score;
      ctxt.setStaffHeight(300);
      score.performLayout(ctxt);
      score.layoutChantLines(ctxt, 800);
      final swash = score.notations.whereType<Porrectus>().single.notes.first;
      final width = swash.bounds.width;
      final height = swash.bounds.height;
      final line = score.lines.first;
      final recorder = ui.PictureRecorder();
      ctxt.attachCanvas(ui.Canvas(recorder));
      line.draw(ctxt);
      recorder.endRecording().dispose();
      expect(line.debugHasCachedPicture, isTrue);

      ctxt.setStaffHeight(300, 0.7);
      score.performLayout(ctxt, force: true);
      score.layoutChantLines(ctxt, 800);
      expect(line.debugHasCachedPicture, isFalse);
      expect(swash.bounds.width / width, closeTo(0.7, 0.00001));
      expect(swash.bounds.height, closeTo(height, 0.00001));
      final svg = score.createSvgNode(ctxt);
      expect(
        svg
            .findAllElements('g')
            .any(
              (node) =>
                  node.getAttribute('id') ==
                  swash.glyphVisualizer!.glyphCode!.code,
            ),
        isTrue,
      );
    });
  });
}
