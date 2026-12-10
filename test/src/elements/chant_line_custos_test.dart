import 'dart:ui' as ui;

import 'package:exsurgat/exsurgat.dart';
import 'package:exsurgat/src/elements/chant_layout_element.dart';
import 'package:exsurgat/src/elements/notation/clefs/clef.dart';
import 'package:exsurgat/src/elements/notation/custos.dart';
import 'package:exsurgat/src/elements/notation/neumes/neume.dart';
import 'package:exsurgat/src/quick_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

class _CountingCustos extends Custos {
  _CountingCustos({super.auto});

  int drawCalls = 0;
  int svgNodeCalls = 0;
  int svgTreeCalls = 0;

  @override
  void draw(ChantContext ctxt) {
    drawCalls++;
  }

  @override
  XmlElement createSvgNode(ChantContext ctxt, [ChantLayoutElement? source]) {
    svgNodeCalls++;
    return QuickSvg.createNode('g');
  }

  @override
  SvgTreeNode createSvgTree(ChantContext ctxt, [ChantLayoutElement? source]) {
    svgTreeCalls++;
    return QuickSvg.createSvgTree('g', {});
  }
}

void main() {
  group('ChantLine ending custos rendering', () {
    for (final clef in ['c4', 'xp4']) {
      test('automatic custos uses next note pitch under $clef', () {
        final document = ChantDocument.fromSource(
          '($clef) a(f)b(g)c(h)d(g)e(f)f(e)g(f)h(g9)i(g0)j(g9)k(g0)l(g9)m(g0) (::)',
        );
        final ctxt = document.ctxt;
        final score = document.score;

        try {
          score
            ..performLayout(ctxt)
            ..layoutChantLines(ctxt, 200);

          expect(score.lines.length, greaterThan(1));
          for (var i = 0; i < score.lines.length - 1; i++) {
            final custos = score.lines[i].custos!;
            final nextLineStart = score.notations
                .skip(score.lines[i + 1].notationsStartIndex)
                .whereType<Neume>()
                .first
                .notes
                .first;
            expect(
              custos.staffPosition,
              (ctxt.activeClef as Clef).pitchToStaffPosition(
                nextLineStart.pitch!,
              ),
            );
            expect(
              custos.staffPosition -
                  (custos.staffPositionOffset?.round() ?? 0) +
                  (custos.staffPositionOffset ?? 0),
              closeTo(
                nextLineStart.staffPosition -
                    nextLineStart.staffPositionOffset.round() +
                    nextLineStart.staffPositionOffset,
                1e-9,
              ),
            );
          }
        } finally {
          score.disposePictureCaches();
          document.dispose();
        }
      });
    }

    test('ends an open brace at a custos that ends the score', () {
      final document = ChantDocument.fromSource('(c4) a(g[ob:1{]h+)');
      final score = document.score;
      final ctxt = document.ctxt;

      try {
        score
          ..performLayout(ctxt)
          ..layoutChantLines(ctxt, 400);

        expect(score.lines, hasLength(1));
        final line = score.lines.single;
        final custos = line.custos!;
        expect(custos, isA<Custos>());
        expect(score.notations.last, same(custos));
        expect(line.braces, hasLength(1));
        expect(line.braces.single.bounds.right, custos.bounds.right);
      } finally {
        score.disposePictureCaches();
        document.dispose();
      }
    });

    for (final explicitEnding in [true, false]) {
      test('renders the ${explicitEnding ? 'explicit' : 'separate automatic'} '
          'ending custos once in canvas and SVG output', () {
        final document = ChantDocument.fromSource('%%\n(c4) A(d+)');
        final ctxt = document.ctxt;
        final score = document.score;
        score
          ..performLayout(ctxt)
          ..layoutChantLines(ctxt, 500);

        final line = score.lines.single;
        final parsedCustos = score.notations.whereType<Custos>().single;
        final parsedCustosIndex = score.notations.indexOf(parsedCustos);
        expect(
          parsedCustosIndex,
          inInclusiveRange(
            line.notationsStartIndex,
            line.notationsStartIndex + line.numNotationsOnLine - 1,
          ),
        );

        final explicitNotation = _CountingCustos()
          ..staffPosition = parsedCustos.staffPosition;
        score.notations[parsedCustosIndex] = explicitNotation;

        final endingCustos = explicitEnding
            ? explicitNotation
            : (_CountingCustos(auto: true)
                ..staffPosition = parsedCustos.staffPosition);
        line.custos = endingCustos;

        ctxt.usePictureCache = false;
        final recorder = ui.PictureRecorder();
        ctxt.attachCanvas(ui.Canvas(recorder));
        line.draw(ctxt);
        recorder.endRecording().dispose();
        expect(explicitNotation.drawCalls, 1);
        expect(endingCustos.drawCalls, 1);

        line.createSvgNode(ctxt);
        expect(explicitNotation.svgNodeCalls, 1);
        expect(endingCustos.svgNodeCalls, 1);

        line.createSvgTree(ctxt);
        expect(explicitNotation.svgTreeCalls, 1);
        expect(endingCustos.svgTreeCalls, 1);
      });
    }

    for (final method in ['createSvgNode', 'createSvgTree']) {
      for (final explicitEnding in [true, false]) {
        test(
          '$method renders the '
          '${explicitEnding ? 'explicit' : 'separate automatic'} ending custos once',
          () {
            final document = ChantDocument.fromSource('%%\n(c4) A(d+)');
            final ctxt = document.ctxt;
            final score = document.score;
            score
              ..performLayout(ctxt)
              ..layoutChantLines(ctxt, 500);

            final line = score.lines.single;
            final parsedCustos = score.notations.whereType<Custos>().single;
            final parsedCustosIndex = score.notations.indexOf(parsedCustos);
            final explicitNotation = _CountingCustos()
              ..staffPosition = parsedCustos.staffPosition;
            score.notations[parsedCustosIndex] = explicitNotation;

            final endingCustos = explicitEnding
                ? explicitNotation
                : (_CountingCustos(auto: true)
                    ..staffPosition = parsedCustos.staffPosition);
            line.custos = endingCustos;

            if (method == 'createSvgNode') {
              line.createSvgNode(ctxt);
              expect(explicitNotation.svgNodeCalls, 1);
              expect(endingCustos.svgNodeCalls, 1);
            } else {
              line.createSvgTree(ctxt);
              expect(explicitNotation.svgTreeCalls, 1);
              expect(endingCustos.svgTreeCalls, 1);
            }
          },
        );
      }
    }
  });
}
