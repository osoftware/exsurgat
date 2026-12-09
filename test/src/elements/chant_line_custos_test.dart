import 'dart:ui' as ui;

import 'package:exsurgat/exsurgat.dart';
import 'package:exsurgat/src/elements/chant_layout_element.dart';
import 'package:exsurgat/src/elements/notation/custos.dart';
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
