import 'package:exsurgat/exsurgat.dart';
import 'package:exsurgat/internals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  test('SVG uses resolved lyric size when text is resized', () {
    final context = ChantContext(textMeasuringStrategy: .svg);
    final lyric = Lyric(context, 'long', LyricType.singleSyllable)
      ..resize = 0.9;
    final node = lyric.createSvgNode(context);
    final span = node.findAllElements('tspan').first;
    final size = context.textStyles['lyric']!['size'] as double;

    expect(
      double.parse(span.getAttribute('font-size')!),
      closeTo(size * 0.9, 0.0001),
    );
    expect(
      lyric.createSvgTree(context).children.first.props['fontSize'],
      size * 0.9,
    );
  });
}
