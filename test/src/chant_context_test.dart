import 'package:exsurgat/src/chant_context.dart';
import 'package:exsurgat/src/chant_theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChantContext glyph scaling', () {
    test('uses the default theme glyph size and multiplier', () {
      final context = ChantContext();

      expect(context.theme.glyphSize, 1 / 16);
      expect(context.theme.glyphMultiplier, 1);
      expect(context.glyphScaling, 1 / 16);
    });

    test('uses glyph scaling from its theme', () {
      final context = ChantContext(
        theme: ChantTheme(glyphSize: 0.1, glyphMultiplier: 2),
      );

      expect(context.glyphScaling, 0.2);
      expect(context.glyphMultiplier, 2);

      context.setStaffHeight(300);

      expect(context.glyphScaling, 1);
      expect(context.glyphMultiplier, 2);
    });

    test('defaults glyph multiplier to one', () {
      final defaultContext = ChantContext()..setGlyphScaling(0.1);
      final explicitContext = ChantContext()..setGlyphScaling(0.1, 1.0);

      expect(defaultContext.glyphScaling, explicitContext.glyphScaling);
      expect(defaultContext.staffInterval, explicitContext.staffInterval);
      expect(defaultContext.glyphMultiplier, 1.0);
    });

    test('scales glyphs independently from staff spacing', () {
      final defaultContext = ChantContext()..setGlyphScaling(0.1);
      final enlargedGlyphsContext = ChantContext()..setGlyphScaling(0.1, 2.0);

      expect(
        enlargedGlyphsContext.glyphScaling,
        defaultContext.glyphScaling * 2,
      );
      expect(enlargedGlyphsContext.staffInterval, defaultContext.staffInterval);
      expect(enlargedGlyphsContext.glyphMultiplier, 2.0);
      expect(
        enlargedGlyphsContext.staffLineWeight,
        defaultContext.staffLineWeight,
      );
    });

    test('scales glyphs independently from staff height', () {
      final defaultContext = ChantContext()..setStaffHeight(300);
      final enlargedGlyphsContext = ChantContext()..setStaffHeight(300, 2.0);

      expect(
        enlargedGlyphsContext.glyphScaling,
        defaultContext.glyphScaling * 2,
      );
      expect(enlargedGlyphsContext.staffInterval, defaultContext.staffInterval);
      expect(
        enlargedGlyphsContext.staffLineWeight,
        defaultContext.staffLineWeight,
      );
    });

    test('preserves independent scaling when definition mode changes', () {
      final context = ChantContext()..setStaffHeight(300, 2.0);
      final staffInterval = context.staffInterval;
      final glyphScaling = context.glyphScaling;

      context.setScaleDefs(false);

      expect(context.staffInterval, staffInterval);
      expect(context.glyphScaling, glyphScaling);
      expect(context.glyphMultiplier, 2.0);

      context.setScaleDefs(true);

      expect(context.staffInterval, staffInterval);
      expect(context.glyphScaling, glyphScaling);
      expect(context.glyphMultiplier, 2.0);
    });
  });
}
