import 'package:exsurgat/internals.dart';
import 'package:exsurgat/src/chant_context.dart';
import 'package:exsurgat/src/text_measurer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('wrapping a title across several lines preserves text and breaks', () {
    final context = ChantContext()..textMeasurer = _FixedWidthTextMeasurer();
    const words =
        'Ad te levávi ánimam meam Deus meus in te confído non erubéscam '
        'neque irrídeant me inimíci mei';
    final title = Title(context, words);

    List<String> wrap(int characters) {
      title.setMaxWidth(context, characters * 10);
      final wrappedLines = _lines(title);
      expect(wrappedLines.join(' '), words);
      expect(title.numLines, wrappedLines.length);
      for (var i = 0; i < wrappedLines.length; i++) {
        expect(wrappedLines[i].length, lessThanOrEqualTo(characters));
        if (i + 1 < wrappedLines.length) {
          final next =
              '${wrappedLines[i]} ${wrappedLines[i + 1].split(' ').first}';
          expect(next.length, greaterThan(characters));
        }
      }
      return wrappedLines;
    }

    expect(wrap(60), hasLength(2));
    expect(wrap(20), [
      'Ad te levávi ánimam',
      'meam Deus meus in te',
      'confído non',
      'erubéscam neque',
      'irrídeant me inimíci',
      'mei',
    ]);
    expect(wrap(14), [
      'Ad te levávi',
      'ánimam meam',
      'Deus meus in',
      'te confído non',
      'erubéscam',
      'neque',
      'irrídeant me',
      'inimíci mei',
    ]);
    expect(wrap(1000), hasLength(1));
    expect(wrap(20), hasLength(6));
  });

  test(
    'wrapping styled text keeps explicit breaks and avoids duplicate breaks',
    () {
      final context = ChantContext()..textMeasurer = _FixedWidthTextMeasurer();
      final title = Title(
        context,
        'Ad te <i>levávi</i> ánimam<br>meam Deus meus '
        '<i>in te confído</i> non erubéscam',
      );

      title.setMaxWidth(context, 120);

      expect(_lines(title), [
        'Ad te levávi',
        'ánimam',
        'meam Deus',
        'meus in te',
        'confído non',
        'erubéscam',
      ]);
      expect(title.numLines, 6);
    },
  );

  test('an over-wide line does not prevent later lines from filling', () {
    final context = ChantContext()..textMeasurer = _FixedWidthTextMeasurer();
    final title = Title(context, 'Supercalifragilistic<br>a b c d e f g h');

    title.setMaxWidth(context, 60);

    expect(_lines(title), ['Supercalifragilistic', 'a b c', 'd e f', 'g h']);
  });

  test('explicit breaks cap each line and remain stable across rewraps', () {
    final context = ChantContext()..textMeasurer = _FixedWidthTextMeasurer();
    const source = 'aa bb cc dd <br>ee ff gg hh';
    final title = Title(context, source);

    title.setMaxWidth(context, 110);
    expect(_lines(title), ['aa bb cc dd ', 'ee ff gg hh']);
    title.setMaxWidth(context, 1000);
    expect(_lines(title), ['aa bb cc dd ', 'ee ff gg hh']);

    final styled = Title(context, '<i>aa </i> bb cc');
    styled.setMaxWidth(context, 30);
    expect(_lines(styled), ['aa', 'bb', 'cc']);
    styled.setMaxWidth(context, 1000);
    expect(_lines(styled), ['aa  bb cc']);
    styled.setMaxWidth(context, 30);
    expect(_lines(styled), ['aa', 'bb', 'cc']);
  });

  test('wrapping searches long lines without measuring every word', () {
    final measurer = _FixedWidthTextMeasurer();
    final context = ChantContext()..textMeasurer = measurer;
    final words = List.filled(256, 'word').join(' ');
    final title = Title(context, words);
    measurer.measurements = 0;
    title.setMaxWidth(context, 10000);
    expect(_lines(title).join(' '), words);
    expect(_lines(title), hasLength(2));
    expect(measurer.measurements, lessThan(40));
  });
}

List<String> _lines(TextElement element) {
  final lines = <String>[''];
  for (final span in element.spans) {
    for (var i = 0; i < span.newLine; i++) {
      lines.add('');
    }
    lines[lines.length - 1] += span.text;
  }
  return lines;
}

class _FixedWidthTextMeasurer extends TextMeasurer {
  int measurements = 0;
  @override
  TextBoundsAlign get align => TextBoundsAlign.top;

  @override
  Rect measureTextBounds(
    TextElement textElement,
    ChantContext context, [
    int? length,
    bool lastLineOnly = false,
  ]) {
    measurements++;
    var remaining = length ?? textElement.text.length;
    var lineWidth = 0;
    var maxLineWidth = 0;
    for (final span in textElement.spans) {
      if (span.newLine > 0) {
        if (!lastLineOnly && lineWidth > maxLineWidth) {
          maxLineWidth = lineWidth;
        }
        lineWidth = 0;
      }
      final taken = span.text.length < remaining ? span.text.length : remaining;
      lineWidth += taken;
      remaining -= taken;
      if (remaining <= 0) break;
    }
    if (lastLineOnly) {
      maxLineWidth = lineWidth;
    } else if (lineWidth > maxLineWidth) {
      maxLineWidth = lineWidth;
    }
    return Rect.fromXYWH(0, 0, maxLineWidth * 10, 10);
  }
}
