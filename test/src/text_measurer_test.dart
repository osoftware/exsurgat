import 'dart:ui' as ui;

import 'package:exsurgat/exsurgat.dart' show ChantDocument;
import 'package:exsurgat/internals.dart';
import 'package:exsurgat/src/chant_context.dart';
import 'package:exsurgat/src/chant_theme.dart';
import 'package:exsurgat/src/text_measurer.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final strategy in TextMeasuringStrategy.values) {
    group('$strategy text metrics cache', () {
      late ChantContext context;
      late Title title;

      setUp(() {
        context = ChantContext(textMeasuringStrategy: strategy);
        title = Title(context, 'Kyrie');
      });

      test('reuses bounds across elements and substring requests', () {
        final measurer = context.textMeasurer;
        final first = measurer.measureTextBounds(title, context);
        final equivalent = Title(context, 'Kyrie');
        expect(measurer.measureTextBounds(equivalent, context), same(first));

        final prefix = measurer.measureTextBounds(title, context, 2);
        expect(
          measurer.measureTextBounds(equivalent, context, 2),
          same(prefix),
        );
        expect(prefix, isNot(same(first)));
      });

      test('tracks text, styles, constraints and line breaks', () {
        final measurer = context.textMeasurer;
        var old = measurer.measureTextBounds(title, context);
        title.spans.first.text = 'Gloria';
        var current = measurer.measureTextBounds(title, context);
        expect(current, isNot(same(old)));

        old = current;
        context.textStyles['title']!['size'] = 30.0;
        current = measurer.measureTextBounds(title, context);
        expect(current, isNot(same(old)));

        old = current;
        context.extraTextStyle['textLength'] = 30.0;
        current = measurer.measureTextBounds(title, context);
        expect(current, isNot(same(old)));

        old = current;
        title.spans.first.newLine = 1;
        current = measurer.measureTextBounds(title, context);
        expect(current, isNot(same(old)));

        old = current;
        title.resize = 0.9;
        current = measurer.measureTextBounds(title, context);
        expect(current, isNot(same(old)));
      });

      test('can measure only the final explicit line', () {
        final title = Title(context, 'Supercalifragilistic<br>a b c d e f g h');
        final fullWidth = context.textMeasurer.measureSubstring(title, context);
        final finalLineWidth = context.textMeasurer.measureSubstring(
          title,
          context,
          null,
          true,
        );

        expect(finalLineWidth, lessThan(fullWidth));
      });

      test('isolates contexts and invalidates on clear and scaling', () {
        final measurer = context.textMeasurer;
        final first = measurer.measureTextBounds(title, context);
        final other = ChantContext(textMeasuringStrategy: strategy);
        expect(
          other.textMeasurer.measureTextBounds(Title(other, 'Kyrie'), other),
          isNot(same(first)),
        );
        context.clearTextCache();
        final cleared = measurer.measureTextBounds(title, context);
        expect(cleared, isNot(same(first)));
        context.setGlyphScaling(0.1);
        expect(
          measurer.measureTextBounds(title, context),
          isNot(same(cleared)),
        );
      });

      test('tracks mutable span styles and strategy changes', () {
        final measurer = context.textMeasurer;
        final span = title.spans.first;
        final style = <String, dynamic>{'font-weight': ui.FontWeight.normal};
        span.propertyArray.add(style);
        final first = measurer.measureTextBounds(title, context);
        style['font-weight'] = ui.FontWeight.bold;
        final changed = measurer.measureTextBounds(title, context);
        expect(changed, isNot(same(first)));
        context.textMeasuringStrategy = strategy == TextMeasuringStrategy.svg
            ? TextMeasuringStrategy.canvas
            : TextMeasuringStrategy.svg;
        expect(
          context.textMeasurer.measureTextBounds(title, context),
          isNot(same(changed)),
        );
      });

      test('invalidates measurements and paragraphs on font change', () async {
        final span = title.spans.first;
        final props = <String, dynamic>{
          'base-font-family': 'serif',
          'base-font-size': 16.0,
        };
        final bounds = context.textMeasurer.measureTextBounds(title, context);
        final paragraph = span.buildParagraph(
          context,
          props,
          ui.TextAlign.start,
        );
        await PaintingBinding.instance.handleSystemMessage({
          'type': 'fontsChange',
        });
        expect(
          context.textMeasurer.measureTextBounds(title, context),
          isNot(same(bounds)),
        );
        expect(
          span.buildParagraph(context, props, ui.TextAlign.start),
          isNot(same(paragraph)),
        );
      });
    });
  }

  test(
    'paragraph cache snapshots mutable features and resolved staff size',
    () {
      final context = ChantContext();
      final span = TextSpan('Kyrie', [], []);
      final features = <ui.FontFeature>[];
      final props = <String, dynamic>{
        'base-font-family': 'serif',
        'base-font-size': 16.0,
        'font-size': FontSize.staffInterval(1),
        'font-variant': features,
      };
      final first = span.buildParagraph(context, props, ui.TextAlign.start);
      features.add(const ui.FontFeature('smcp'));
      final changed = span.buildParagraph(context, props, ui.TextAlign.start);
      expect(changed, isNot(same(first)));
      context.staffInterval *= 2;
      expect(
        span.buildParagraph(context, props, ui.TextAlign.start),
        isNot(same(changed)),
      );
      final previous = span.buildParagraph(context, props, ui.TextAlign.start);
      context.clearTextCache();
      expect(
        span.buildParagraph(context, props, ui.TextAlign.start),
        isNot(same(previous)),
      );
    },
  );

  test(
    'font notifications and explicit clearing invalidate pictures',
    () async {
      final document = ChantDocument.fromSource('%%\nKy(c)rie(d)');
      final context = document.ctxt;
      final score = document.score;
      score.performLayout(context);
      score.layoutChantLines(context, 800);
      final line = score.lines.first;

      void draw() {
        final recorder = ui.PictureRecorder();
        context.attachCanvas(ui.Canvas(recorder));
        line.draw(context);
        recorder.endRecording();
      }

      draw();
      final first = line.debugPictureSignature;
      await PaintingBinding.instance.handleSystemMessage({
        'type': 'fontsChange',
      });
      draw();
      final afterFontChange = line.debugPictureSignature;
      expect(afterFontChange, isNot(same(first)));
      context.clearTextCache();
      draw();
      expect(line.debugPictureSignature, isNot(same(afterFontChange)));
    },
  );
}
