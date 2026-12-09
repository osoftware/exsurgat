import 'dart:ui' as ui;

import 'package:exsurgat/exsurgat.dart';
import 'package:exsurgat/src/elements/notation/neumes/note.dart';
import 'package:exsurgat/src/glyphs.dart';
import 'package:exsurgat/src/quick_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Negative glyph fill', () {
    test(
      'QuickSvg defaults to white and applies custom fill only to holes',
      () {
        final glyph = glyphs[GlyphCode.punctumCavum]!;
        final defaultNodes = QuickSvg.nodesForGlyph(glyph, QuickSvg.createNode);
        expect(defaultNodes.first.getAttribute('fill'), isNull);
        expect(defaultNodes.last.getAttribute('fill'), '#fff');
        expect(QuickSvg.svgFragmentForGlyph(glyph), contains('fill="#fff"'));
        final tree = QuickSvg.nodesForGlyph(
          glyph,
          QuickSvg.createSvgTree,
          negativeFillColor: '#12345680',
        );
        expect(tree.first.props['fill'], isNull);
        expect(tree.last.props['fill'], '#12345680');
      },
    );

    test('all definition caches refresh across theme and scale changes', () {
      final ctxt = ChantContext();
      final note = Note()..setGlyph(ctxt, GlyphCode.punctumCavum);
      note.setGlyph(ctxt, GlyphCode.punctumQuadratum);
      for (final color in [
        const ui.Color(0xFFFFFFFF),
        const ui.Color(0x80123456),
        const ui.Color(0xFFABCDEF),
      ]) {
        ctxt.theme = ctxt.theme.copyWith(negativeFillColor: color);
        for (final scaled in [true, false]) {
          ctxt.setScaleDefs(scaled);
          ctxt.setGlyphScaling(0.1);
          final expected =
              '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}'
              '${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(0, 2)}';
          final code = GlyphCode.punctumCavum.code;
          final node = ctxt.defsNode.childElements.singleWhere(
            (element) => element.getAttribute('id') == code,
          );
          expect(node.childElements.first.getAttribute('fill'), isNull);
          expect(node.childElements.last.getAttribute('fill'), expected);
          expect(ctxt.defs[code], contains('fill="$expected"'));
          final tree = ctxt.makeDefs
              .map((make) => make())
              .singleWhere((element) => element.props['id'] == code);
          expect(tree.children.first.props['fill'], isNull);
          expect(tree.children.last.props['fill'], expected);
          expect(ctxt.defs, contains(GlyphCode.punctumQuadratum.code));
        }
      }
    });

    test('score SVG exports use configured fill in both styling modes', () {
      for (final mode in StylingMode.values) {
        final ctxt = ChantContext(
          stylingMode: mode,
          theme: ChantTheme(negativeFillColor: const ui.Color(0xFF123456)),
        );
        final doc = ChantDocument.fromSource(
          'negative-fill-color: #123456;\n%%\nA(gr)',
          ctxt,
        );
        final score = doc.score;
        score.performLayout(ctxt);
        score.layoutChantLines(ctxt, 800);
        final svg = score.createSvgNode(ctxt);
        final definition = svg
            .findAllElements('g')
            .singleWhere(
              (element) =>
                  element.getAttribute('id') == GlyphCode.punctumCavum.code,
            );
        expect(definition.childElements.last.getAttribute('fill'), '#123456ff');
        final defs = score.createSvgTree(ctxt).children.first.children.first;
        final tree = defs.children.singleWhere(
          (element) =>
              element is SvgTreeNode &&
              element.props['id'] == GlyphCode.punctumCavum.code,
        );
        expect(tree.children.last.props['fill'], '#123456ff');
      }
    });

    test('canvas paints hole color even for selected glyph', () async {
      final ctxt = ChantContext(
        theme: ChantTheme(negativeFillColor: const ui.Color(0xFFFF0000)),
      )..setGlyphScaling(0.5);
      final note = Note()
        ..staffPosition = 0
        ..selected = true
        ..setGlyph(ctxt, GlyphCode.punctumCavum);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..translate(80, 80);
      ctxt.attachCanvas(canvas);
      note.draw(ctxt);
      final picture = recorder.endRecording();
      final image = await picture.toImage(160, 160);
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      List<int> pixel(int x, int y) {
        final offset = (y * 160 + x) * 4;
        return [for (var i = 0; i < 4; i++) bytes.getUint8(offset + i)];
      }

      expect(pixel(105, 80), [255, 0, 0, 255]);
      expect(pixel(85, 80), [0, 123, 167, 255]);
      image.dispose();
      picture.dispose();
    });

    test('theme change invalidates cached line picture without relayout', () {
      final doc = ChantDocument.fromSource('%%\nA(gr)');
      final ctxt = doc.ctxt;
      final score = doc.score;
      score.performLayout(ctxt);
      score.layoutChantLines(ctxt, 800);
      final line = score.lines.first;

      void draw() {
        final recorder = ui.PictureRecorder();
        ctxt.attachCanvas(ui.Canvas(recorder));
        line.draw(ctxt);
        recorder.endRecording().dispose();
      }

      draw();
      final oldSignature = line.debugPictureSignature;
      ctxt.theme = ctxt.theme.copyWith(
        negativeFillColor: const ui.Color(0xFF123456),
      );
      draw();
      expect(line.debugPictureSignature, isNot(oldSignature));
      final signature = line.debugPictureSignature;
      draw();
      expect(line.debugPictureSignature, signature);
      line.disposePictureCache();
    });
  });
}
