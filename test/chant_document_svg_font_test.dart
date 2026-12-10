import 'package:exsurgat/exsurgat.dart';
import 'package:exsurgat/internals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  test('choral sign CSS uses the staff-resolved font size', () {
    final context = ChantContext();
    final css = context.createStyleCss();
    final expectedSize = context.theme.choralSign.size!.resolve(
      context.theme.baseTextStyle.size.deviceIndependent,
      context,
    );
    final choralSignRule = css
        .split('\n')
        .singleWhere((rule) => rule.startsWith('.choralSign'));

    expect(choralSignRule, contains('font-size:${expectedSize}px;'));
    expect(choralSignRule, isNot(contains('NaN')));
  });

  test('choral sign size tracks staff scaling', () {
    final context = ChantContext();
    final initialSize = context.textStyles['choralSign']!['size'];

    context.setStaffHeight(200);

    final expectedSize = context.theme.choralSign.size!.resolve(
      context.theme.baseTextStyle.size.deviceIndependent,
      context,
    );
    expect(context.textStyles['choralSign']!['size'], expectedSize);
    expect(context.textStyles['choralSign']!['size'], isNot(initialSize));
  });

  group('ChantDocument SVG font export', () {
    test('dropCap font from GABC header loads correctly', () {
      final gabc = '''text-style.dropCap.font: SolesmesCaps;
%%
(c3)Ex(e)súr(g)gat(h)
''';

      final doc = ChantDocument.fromSource(gabc);
      doc.score.performLayout(doc.ctxt);
      doc.score.layoutChantLines(doc.ctxt, 600);

      // Verify theme loaded correctly from GABC header
      final dropCapStyle = doc.ctxt.textStyles['dropCap'];
      expect(dropCapStyle, isNotNull, reason: 'dropCap style not found');
      expect(
        dropCapStyle!['font'],
        contains('SolesmesCaps'),
        reason: 'dropCap font should be SolesmesCaps',
      );
    });

    test('regular lyric font loads correctly', () {
      final gabc = '''%%
(c3)Ex(e)súr(g)gat(h)
''';

      final doc = ChantDocument.fromSource(gabc);
      doc.score.performLayout(doc.ctxt);
      doc.score.layoutChantLines(doc.ctxt, 600);

      // Verify theme loaded correctly
      final lyricStyle = doc.ctxt.textStyles['lyric'];
      expect(lyricStyle, isNotNull, reason: 'lyric style not found');
      expect(
        lyricStyle!['font'],
        isNotNull,
        reason: 'lyric should have font defined',
      );
    });
  });

  group('SVG lyric positioning', () {
    test('SVG measurements honor each text element style', () {
      final theme = ChantTheme(
        baseTextStyle: const BaseTextStyle(font: 'serif', size: Scalar(20)),
        lyric: const TextStyleDefinition(size: RelativeFontSize(2)),
        title: const TextStyleDefinition(size: RelativeFontSize(0.5)),
      );
      final canvas = ChantContext(theme: theme);
      final svg = ChantContext(theme: theme, textMeasuringStrategy: .svg);
      const text = 'Kyrie';
      final canvasLyric = Lyric(canvas, text, LyricType.singleSyllable);
      final svgLyric = Lyric(svg, text, LyricType.singleSyllable);
      final canvasTitle = Title(canvas, text);
      final svgTitle = Title(svg, text);

      final canvasLyricWidth = canvas.textMeasurer.measureSubstring(
        canvasLyric,
        canvas,
      );
      final svgLyricWidth = svg.textMeasurer.measureSubstring(svgLyric, svg);
      final canvasTitleWidth = canvas.textMeasurer.measureSubstring(
        canvasTitle,
        canvas,
      );
      final svgTitleWidth = svg.textMeasurer.measureSubstring(svgTitle, svg);

      expect(svgLyricWidth, closeTo(canvasLyricWidth, 0.01));
      expect(svgTitleWidth, closeTo(canvasTitleWidth, 0.01));
      expect(svgLyricWidth, closeTo(svgTitleWidth * 4, 0.01));

      final canvasWrappedTitle = Title(canvas, 'Kyrie eleison gloria');
      final svgWrappedTitle = Title(svg, 'Kyrie eleison gloria');
      canvasWrappedTitle.setMaxWidth(canvas, 60);
      svgWrappedTitle.setMaxWidth(svg, 60);
      expect(canvasWrappedTitle.numLines, greaterThan(1));
      expect(svgWrappedTitle.numLines, canvasWrappedTitle.numLines);
    });

    test('substring measurements match canvas across styled spans', () {
      final canvas = ChantContext();
      final svg = ChantContext(textMeasuringStrategy: .svg);
      final canvasLyric = Lyric(
        canvas,
        'str<b>at</b>a',
        LyricType.singleSyllable,
      );
      final svgLyric = Lyric(svg, 'str<b>at</b>a', LyricType.singleSyllable);

      for (final length in [1, 3, 4, 5, 6]) {
        expect(
          svg.textMeasurer.measureSubstring(svgLyric, svg, length),
          closeTo(
            canvas.textMeasurer.measureSubstring(canvasLyric, canvas, length),
            0.01,
          ),
          reason: 'prefix length $length',
        );
      }
    });

    test('exported lyrics align with canvas vowel positioning', () {
      const source = '%%\n(c3)strata(g) <b>Do</b>minus(h) Ave(i)';
      final canvas = ChantDocument.fromSource(source);
      final svgContext = ChantContext(textMeasuringStrategy: .svg);
      final svg = ChantDocument.fromSource(source, svgContext);
      for (final document in [canvas, svg]) {
        document.score
          ..performLayout(document.ctxt)
          ..layoutChantLines(document.ctxt, 800);
      }

      final canvasLyrics = canvas.score.notations
          .expand((n) => n.lyrics)
          .toList();
      final svgLyrics = svg.score.notations.expand((n) => n.lyrics).toList();
      final svgTexts = svg.score
          .createSvgNode(svgContext)
          .findAllElements('text')
          .where((element) => element.getAttribute('class') == 'lyric')
          .toList();
      expect(svgLyrics.length, canvasLyrics.length);
      expect(svgLyrics.length, greaterThan(1));
      expect(svgTexts, hasLength(svgLyrics.length));
      for (var i = 0; i < svgLyrics.length; i++) {
        final lyric = svgLyrics[i];
        expect(
          lyric.origin.x,
          closeTo(canvasLyrics[i].origin.x, 0.01),
          reason: lyric.originalText,
        );
        expect(
          double.parse(svgTexts[i].getAttribute('x')!),
          closeTo(canvasLyrics[i].bounds.x, 0.01),
          reason: lyric.originalText,
        );
      }
    });
  });
}
