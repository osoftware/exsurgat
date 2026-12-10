import 'dart:io';
import 'dart:ui' as ui;

import 'package:exsurgat/exsurgat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('paginated score canvas and SVG', () async {
    final directory = Uri.directory('test/golden/cases/paginated/');
    final source = await File.fromUri(directory.resolve('source.gabc'))
        .readAsString();
    final document = ChantDocument.fromSource(source);
    final score = document.score;
    final context = document.ctxt;
    try {
      score
        ..performLayout(context)
        ..layoutChantLines(context, 320)
        ..paginate(140);

      final pageCount = File.fromUri(directory.resolve('page_count.txt'));
      if (autoUpdateGoldenFiles) {
        await pageCount.writeAsString('${score.pages.length}\n');
      } else {
        expect('${score.pages.length}\n', await pageCount.readAsString());
      }

      for (var index = 0; index < score.pages.length; index++) {
        final page = score.pages[index];
        final recorder = ui.PictureRecorder();
        context.attachCanvas(ui.Canvas(recorder));
        score.drawPage(context, page);
        final picture = recorder.endRecording();
        try {
          final image = await picture.toImage(
            page.bounds.width.ceil(),
            page.bounds.height.ceil(),
          );
          try {
            await expectLater(
              image,
              matchesGoldenFile('cases/paginated/page_$index.png'),
            );
          } finally {
            image.dispose();
          }
        } finally {
          picture.dispose();
        }
      }
    } finally {
      score.disposePictureCaches();
      document.dispose();
    }

    final svgContext = ChantContext(textMeasuringStrategy: .svg);
    final svgDocument = ChantDocument.fromSource(source, svgContext);
    try {
      final svgScore = svgDocument.score;
      svgScore
        ..performLayout(svgContext)
        ..layoutChantLines(svgContext, 320)
        ..paginate(140);
      final pageCount = File.fromUri(directory.resolve('svg_page_count.txt'));
      if (autoUpdateGoldenFiles) {
        await pageCount.writeAsString('${svgScore.pages.length}\n');
      } else {
        expect('${svgScore.pages.length}\n', await pageCount.readAsString());
      }
      for (var index = 0; index < svgScore.pages.length; index++) {
        final svg = svgScore.pages[index]
            .createSvgNode(svgContext)
            .toXmlString(pretty: true, indent: '  ');
        final golden = File.fromUri(directory.resolve('page_$index.svg'));
        if (autoUpdateGoldenFiles) {
          await golden.writeAsString(svg);
        } else {
          expect(svg, await golden.readAsString(), reason: 'page $index SVG');
        }
      }
    } finally {
      svgDocument.score.disposePictureCaches();
      svgDocument.dispose();
    }
  });
}
