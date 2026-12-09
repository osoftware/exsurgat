import 'dart:ui';

import 'package:exsurgat/src/core.dart';
import 'package:flutter/foundation.dart';

import 'chant_context.dart';
import 'drawing.dart';
import 'gabc.dart';

/// Default style for all texts, overriden by [TextStyleDefinition] for specific
/// text classes.
class BaseTextStyle {
  /// Font list using CSS syntax.
  final String font;

  /// Font size.
  final Scalar size;

  /// Font weight.
  final FontWeight? fontWeight;

  /// FontStyle.
  final FontStyle? fontStyle;

  /// Font features.
  final List<FontFeature> features;

  const BaseTextStyle({
    required this.font,
    required this.size,
    this.fontWeight,
    this.fontStyle,
    this.features = const [],
  });

  /// Serialized representation of this base text style.
  Map<String, String> toMap() => {
    'font': font,
    'size': '$size',
    'font-weight': ?fontWeight?.toSvgString(),
    'font-style': ?fontStyle?.toSvgString(),
    if (features.isNotEmpty)
      'font-variant': features.map((f) => f.toSvgString()).join(' '),
  };

  factory BaseTextStyle.fromMap(Map<String, dynamic> map) {
    return BaseTextStyle(
      font: map['font'] as String? ?? kDefaultBaseTextStyle.font,
      size: Scalar.tryParse('${map['size']}') ?? kDefaultBaseTextStyle.size,
      fontWeight:
          FontWeightSvg.tryParse(map['font-weight']) ??
          kDefaultBaseTextStyle.fontWeight,
      fontStyle:
          FontStyleSvg.tryParse(map['font-style']) ??
          kDefaultBaseTextStyle.fontStyle,
      features: FontFeatureSvg.parseVariants(map['font-variant']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BaseTextStyle &&
      font == other.font &&
      size == other.size &&
      fontWeight == other.fontWeight &&
      fontStyle == other.fontStyle &&
      listEquals(features, other.features);

  @override
  int get hashCode => Object.hash(
    font,
    size,
    fontWeight,
    fontStyle,
    Object.hashAllUnordered(features),
  );
}

/// Splits a CSS font list into list of family names.
List<String> parseFontFallback(String css) => css
    .split(RegExp(", ?"))
    .map((f) => f.replaceAll(RegExp(r"^'|'$"), ''))
    .toList();

/// Base class for text-size resolution strategies.
sealed class FontSize {
  const FontSize();

  factory FontSize.inherit() = InheritedFontSize;

  factory FontSize.relative(double factor) = RelativeFontSize;

  factory FontSize.staffInterval(double multiplier) = StaffIntervalFontSize;

  factory FontSize.absolute(Scalar size) = AbsoluteFontSize;

  /// Resolves the concrete font size.
  double resolve(double baseSize, ChantContext ctxt);

  static FontSize? tryParse(String? text) {
    if (text == null) return null;
    if (text == 'inherit') return FontSize.inherit();
    if (text.endsWith('%')) {
      final value = text.substring(0, text.length - 1);
      return FontSize.relative(double.parse(value) / 100);
    }
    if (text.endsWith('#')) {
      final value = text.substring(0, text.length - 1);
      return FontSize.staffInterval(double.parse(value));
    }
    return Scalar.tryParse(text).bind(FontSize.absolute);
  }
}

/// Font size as a factor of the base text style size.
class InheritedFontSize extends FontSize {
  const InheritedFontSize();

  @override
  double resolve(double baseSize, ChantContext ctxt) => baseSize;

  @override
  bool operator ==(Object other) => other is InheritedFontSize;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'inherit';
}

class RelativeFontSize extends FontSize {
  final double factor;

  const RelativeFontSize(this.factor);

  @override
  double resolve(double baseSize, ChantContext ctxt) => baseSize * factor;

  @override
  bool operator ==(Object other) =>
      other is RelativeFontSize && factor == other.factor;

  @override
  int get hashCode => factor.hashCode;

  @override
  String toString() => '${(factor * 100).toInt()}%';
}

/// Font size derived from the staff interval of the [ChantContext].
class StaffIntervalFontSize extends FontSize {
  final double multiplier;

  const StaffIntervalFontSize(this.multiplier);

  @override
  double resolve(double baseSize, ChantContext ctxt) =>
      ctxt.staffInterval * multiplier;

  @override
  bool operator ==(Object other) =>
      other is StaffIntervalFontSize && multiplier == other.multiplier;

  @override
  int get hashCode => multiplier.hashCode;

  @override
  String toString() => '$multiplier#';
}

/// Fixed font size, independent of context.
class AbsoluteFontSize extends FontSize {
  final Scalar size;

  const AbsoluteFontSize(this.size);

  @override
  double resolve(double baseSize, ChantContext ctxt) => size.deviceIndependent;

  @override
  bool operator ==(Object other) =>
      other is AbsoluteFontSize && size == other.size;

  @override
  int get hashCode => size.hashCode;

  @override
  String toString() => size.toString();
}

/// Style for a text class.
class TextStyleDefinition {
  const TextStyleDefinition({
    this.font,
    this.fontWeight,
    this.fontStyle,
    this.size,
    this.color,
    this.features,
  });

  factory TextStyleDefinition.fromMap(
    Map<String, dynamic> map,
    TextStyleDefinition? defaults,
  ) {
    final fontVariant = map['font-variant'];
    return TextStyleDefinition(
      font: map['font'] == 'inherit'
          ? null
          : map['font'] as String? ?? defaults?.font,
      size: switch (FontSize.tryParse(map['size'])) {
        InheritedFontSize() => null,
        null => defaults?.size,
        final f => f,
      },
      fontWeight: map['font-weight'] == 'inherit'
          ? null
          : FontWeightSvg.tryParse(map['font-weight']) ?? defaults?.fontWeight,
      fontStyle: map['font-style'] == 'inherit'
          ? null
          : FontStyleSvg.tryParse(map['font-style']) ?? defaults?.fontStyle,
      features: !map.containsKey('font-variant')
          ? defaults?.features
          : fontVariant == 'inherit'
          ? null
          : FontFeatureSvg.parseVariants(fontVariant as String?),
      color: map['color'] == 'inherit'
          ? null
          : parseColor(map['color']) ?? defaults?.color,
    );
  }

  /// Font list using CSS syntax. Null inherits the [BaseTextStyle] font.
  final String? font;

  /// Font weight. Null inherits the [BaseTextStyle] font weight.
  final FontWeight? fontWeight;

  /// Font style. Null inherits the [BaseTextStyle] font style.
  final FontStyle? fontStyle;

  /// Size resolution strategy. Null inherits the base text style size.
  final FontSize? size;

  /// Text color. Overrides [ChantTheme.textColor] but not [ChantTheme.rubricColor].
  final Color? color;

  /// Font features. Null inherits base features; an empty list disables them.
  final List<FontFeature>? features;

  /// Serialized representation of this text style.
  Map<String, String> toMap([TextStyleDefinition? defaults]) => {
    if (defaults == null || font != defaults.font) 'font': font ?? 'inherit',
    if (defaults == null || size != defaults.size)
      'size': size?.toString() ?? 'inherit',
    if (defaults == null || color != defaults.color)
      'color': color?.toSvgString() ?? 'inherit',
    if (defaults == null || fontWeight != defaults.fontWeight)
      'font-weight': fontWeight?.toSvgString() ?? 'inherit',
    if (defaults == null || fontStyle != defaults.fontStyle)
      'font-style': fontStyle?.toSvgString() ?? 'inherit',
    if (defaults == null || !listEquals(features, defaults.features))
      'font-variant': features == null
          ? 'inherit'
          : features!.isEmpty
          ? 'normal'
          : features!.map((f) => f.toSvgString()).join(' '),
  };

  /// Values used to omit properties that match this style when written to a
  /// GABC header, resolving inherited properties against [baseTextStyle].
  Map<String, String> toHeaderDefaults(BaseTextStyle baseTextStyle) {
    final effectiveFeatures = features ?? baseTextStyle.features;
    return {
      'font': font ?? baseTextStyle.font,
      'size': size?.toString() ?? 'inherit',
      'color': color?.toSvgString() ?? '',
      'font-weight':
          (fontWeight ?? baseTextStyle.fontWeight ?? FontWeight.normal)
              .toSvgString()!,
      'font-style': (fontStyle ?? baseTextStyle.fontStyle ?? FontStyle.normal)
          .toSvgString()!,
      'font-variant': effectiveFeatures.isEmpty
          ? 'normal'
          : effectiveFeatures.map((feature) => feature.toSvgString()).join(' '),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is TextStyleDefinition &&
      font == other.font &&
      size == other.size &&
      fontWeight == other.fontWeight &&
      fontStyle == other.fontStyle &&
      listEquals(features, other.features) &&
      color == other.color;

  @override
  int get hashCode => Object.hash(
    font,
    size,
    fontWeight,
    fontStyle,
    features == null ? null : Object.hashAllUnordered(features!),
    color,
  );
}

extension FontWeightSvg on FontWeight? {
  String? toSvgString() => switch (this) {
    null => null,
    FontWeight.normal => 'normal',
    FontWeight.bold => 'bold',
    FontWeight(:final value) => value.toString(),
  };

  static FontWeight? tryParse(String? value) => switch (value) {
    null => null,
    'normal' => FontWeight.normal,
    'bold' => FontWeight.bold,
    _ => int.tryParse(value).bind(FontWeight.new),
  };
}

extension FontStyleSvg on FontStyle? {
  String? toSvgString() => switch (this) {
    null => null,
    FontStyle.normal => 'normal',
    FontStyle.italic => 'italic',
  };

  static FontStyle? tryParse(String? value) => switch (value) {
    'normal' => .normal,
    'italic' => .italic,
    _ => null,
  };
}

extension FontFeatureSvg on FontFeature? {
  String toSvgString() => switch (this?.feature) {
    'smcp' => 'small-caps',
    'hist' => 'historical-forms',
    'hlig' => 'historical-ligatures',
    'calt' => 'contextual',
    _ => '',
  };

  static List<FontFeature> parseVariants(String? value) => switch (value) {
    null => [],
    final s =>
      s
          .split(' ')
          .map(
            (feature) => switch (feature) {
              'small-caps' => FontFeature('smcp'),
              'historical-forms' => FontFeature.historicalForms(),
              'historical-ligatures' => FontFeature.historicalLigatures(),
              'contextual' => FontFeature.contextualAlternates(),
              _ => null,
            },
          )
          .whereType<FontFeature>()
          .toList(),
  };
}

/// All coloring, spacing and text styling that can be configured for a chant rendering.
class ChantTheme {
  final BaseTextStyle baseTextStyle;
  late final TextStyleDefinition supertitle;
  late final TextStyleDefinition title;
  late final TextStyleDefinition subtitle;
  late final TextStyleDefinition leftRight;
  late final TextStyleDefinition annotation;
  late final TextStyleDefinition dropCap;
  late final TextStyleDefinition aboveLine;
  late final TextStyleDefinition choralSign;
  late final TextStyleDefinition lyric;
  late final TextStyleDefinition translation;

  /// Text color for the main body of the chant.
  final Color textColor;

  /// Text color for rubrics, such as instructions.
  final Color rubricColor;

  /// Fill color for neume glyphs.
  final Color neumeColor;

  /// Fill color for negative glyph paths, such as the hollow in a punctum cavum.
  ///
  /// Match this color to the rendered background; it does not create a
  /// transparent cutout.
  final Color negativeFillColor;

  /// Color of the staff lines.
  final Color staffLineColor;

  /// Color of the dividers (pauses).
  final Color dividerLineColor;

  /// Color used to indicate selection.
  final Color selectionColor;

  final double minLedgerSeparation;
  final double minSpaceAboveStaff;
  final double minSpaceBelowStaff;
  final double spaceBetweenSystems;

  /// Base glyph scale relative to the Punctum width.
  ///
  /// Indirectly affects staff size.
  final double glyphSize;

  /// Glyph scale relative to [glyphSize].
  ///
  /// Does not affect staff size.
  final double glyphMultiplier;

  /// Number of lines the drop cap spans, from 0 to 4. 0 disables the drop cap.
  final int initialLines;

  /// Creates a new theme. Unspecified parameters fall back to the default theme.
  ChantTheme({
    this.baseTextStyle = kDefaultBaseTextStyle,
    this.textColor = ChantColors.nigric,
    this.rubricColor = ChantColors.rubric,
    this.neumeColor = ChantColors.nigric,
    this.negativeFillColor = const Color(0xFFFFFFFF),
    this.staffLineColor = ChantColors.rubric,
    this.dividerLineColor = ChantColors.nigric,
    this.selectionColor = ChantColors.caeruleus,
    this.minLedgerSeparation = kDefaultMinLedgerSeparation,
    this.minSpaceAboveStaff = kDefaultMinSpaceAboveStaff,
    this.minSpaceBelowStaff = kDefaultMinSpaceBelowStaff,
    this.spaceBetweenSystems = kDefaultSpaceBetweenSystems,
    this.glyphSize = kDefaultGlyphSize,
    this.glyphMultiplier = kDefaultGlyphMultiplier,
    int initialLines = kDefaultInitialLines,
    TextStyleDefinition? supertitle,
    TextStyleDefinition? title,
    TextStyleDefinition? subtitle,
    TextStyleDefinition? leftRight,
    TextStyleDefinition? annotation,
    TextStyleDefinition? dropCap,
    TextStyleDefinition? aboveLine,
    TextStyleDefinition? choralSign,
    TextStyleDefinition? lyric,
    TextStyleDefinition? translation,
  }) : initialLines = initialLines.clamp(0, 4),
       supertitle = supertitle ?? kDefaultTextStyles['supertitle']!,
       title = title ?? kDefaultTextStyles['title']!,
       subtitle = subtitle ?? kDefaultTextStyles['subtitle']!,
       leftRight = leftRight ?? kDefaultTextStyles['leftRight']!,
       annotation = annotation ?? kDefaultTextStyles['annotation']!,
       dropCap = dropCap ?? kDefaultTextStyles['dropCap']!,
       aboveLine = aboveLine ?? kDefaultTextStyles['al']!,
       choralSign = choralSign ?? kDefaultTextStyles['choralSign']!,
       lyric = lyric ?? kDefaultTextStyles['lyric']!,
       translation = translation ?? kDefaultTextStyles['translation']!;

  Map<String, TextStyleDefinition> get textStyles => {
    'supertitle': supertitle,
    'title': title,
    'subtitle': subtitle,
    'leftRight': leftRight,
    'annotation': annotation,
    'dropCap': dropCap,
    'al': aboveLine,
    'choralSign': choralSign,
    'lyric': lyric,
    'translation': translation,
  };

  ChantTheme copyWith({
    BaseTextStyle? baseTextStyle,
    Color? textColor,
    Color? rubricColor,
    Color? neumeColor,
    Color? negativeFillColor,
    Color? staffLineColor,
    Color? dividerLineColor,
    Color? selectionColor,
    double? minLedgerSeparation,
    double? minSpaceAboveStaff,
    double? minSpaceBelowStaff,
    double? spaceBetweenSystems,
    double? glyphSize,
    double? glyphMultiplier,
    int? initialLines,
    TextStyleDefinition? supertitle,
    TextStyleDefinition? title,
    TextStyleDefinition? subtitle,
    TextStyleDefinition? leftRight,
    TextStyleDefinition? annotation,
    TextStyleDefinition? dropCap,
    TextStyleDefinition? aboveLine,
    TextStyleDefinition? choralSign,
    TextStyleDefinition? lyric,
    TextStyleDefinition? translation,
  }) => ChantTheme(
    baseTextStyle: baseTextStyle ?? this.baseTextStyle,
    textColor: textColor ?? this.textColor,
    rubricColor: rubricColor ?? this.rubricColor,
    neumeColor: neumeColor ?? this.neumeColor,
    negativeFillColor: negativeFillColor ?? this.negativeFillColor,
    staffLineColor: staffLineColor ?? this.staffLineColor,
    dividerLineColor: dividerLineColor ?? this.dividerLineColor,
    selectionColor: selectionColor ?? this.selectionColor,
    minLedgerSeparation: minLedgerSeparation ?? this.minLedgerSeparation,
    minSpaceAboveStaff: minSpaceAboveStaff ?? this.minSpaceAboveStaff,
    minSpaceBelowStaff: minSpaceBelowStaff ?? this.minSpaceBelowStaff,
    spaceBetweenSystems: spaceBetweenSystems ?? this.spaceBetweenSystems,
    glyphSize: glyphSize ?? this.glyphSize,
    glyphMultiplier: glyphMultiplier ?? this.glyphMultiplier,
    initialLines: initialLines ?? this.initialLines,
    supertitle: supertitle ?? this.supertitle,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    leftRight: leftRight ?? this.leftRight,
    annotation: annotation ?? this.annotation,
    dropCap: dropCap ?? this.dropCap,
    aboveLine: aboveLine ?? this.aboveLine,
    choralSign: choralSign ?? this.choralSign,
    lyric: lyric ?? this.lyric,
    translation: translation ?? this.translation,
  );

  @override
  bool operator ==(Object other) =>
      other is ChantTheme &&
      baseTextStyle == other.baseTextStyle &&
      textColor == other.textColor &&
      rubricColor == other.rubricColor &&
      neumeColor == other.neumeColor &&
      negativeFillColor == other.negativeFillColor &&
      staffLineColor == other.staffLineColor &&
      dividerLineColor == other.dividerLineColor &&
      selectionColor == other.selectionColor &&
      minLedgerSeparation == other.minLedgerSeparation &&
      minSpaceAboveStaff == other.minSpaceAboveStaff &&
      minSpaceBelowStaff == other.minSpaceBelowStaff &&
      spaceBetweenSystems == other.spaceBetweenSystems &&
      glyphSize == other.glyphSize &&
      glyphMultiplier == other.glyphMultiplier &&
      initialLines == other.initialLines &&
      supertitle == other.supertitle &&
      title == other.title &&
      subtitle == other.subtitle &&
      leftRight == other.leftRight &&
      annotation == other.annotation &&
      dropCap == other.dropCap &&
      aboveLine == other.aboveLine &&
      choralSign == other.choralSign &&
      lyric == other.lyric &&
      translation == other.translation;

  @override
  int get hashCode => Object.hashAll([
    baseTextStyle,
    textColor,
    rubricColor,
    neumeColor,
    negativeFillColor,
    staffLineColor,
    dividerLineColor,
    selectionColor,
    minLedgerSeparation,
    minSpaceAboveStaff,
    minSpaceBelowStaff,
    spaceBetweenSystems,
    glyphSize,
    glyphMultiplier,
    initialLines,
    supertitle,
    title,
    subtitle,
    leftRight,
    annotation,
    dropCap,
    aboveLine,
    choralSign,
    lyric,
    translation,
  ]);

  /// Updates [header] with this theme's values, compatible with [GabcHeader].
  ///
  /// Values that differ from the default theme are set; values that equal the
  /// default are removed from the header.
  void updateHeader(GabcHeader header) {
    header.put(
      'text-color',
      textColor.toSvgString(),
      kDefaultTheme.textColor.toSvgString(),
    );
    header.put(
      'rubric-color',
      rubricColor.toSvgString(),
      kDefaultTheme.rubricColor.toSvgString(),
    );
    header.put(
      'neume-color',
      neumeColor.toSvgString(),
      kDefaultTheme.neumeColor.toSvgString(),
    );
    header.put(
      'negative-fill-color',
      negativeFillColor.toSvgString(),
      kDefaultTheme.negativeFillColor.toSvgString(),
    );
    header.put(
      'staff-line-color',
      staffLineColor.toSvgString(),
      kDefaultTheme.staffLineColor.toSvgString(),
    );
    header.put(
      'divider-line-color',
      dividerLineColor.toSvgString(),
      kDefaultTheme.dividerLineColor.toSvgString(),
    );
    header.put(
      'selection-color',
      selectionColor.toSvgString(),
      kDefaultTheme.selectionColor.toSvgString(),
    );
    header.put(
      'min-ledger-separation',
      '$minLedgerSeparation',
      '${kDefaultTheme.minLedgerSeparation}',
    );
    header.put(
      'min-space-above-staff',
      '$minSpaceAboveStaff',
      '${kDefaultTheme.minSpaceAboveStaff}',
    );
    header.put(
      'min-space-below-staff',
      '$minSpaceBelowStaff',
      '${kDefaultTheme.minSpaceBelowStaff}',
    );
    header.put(
      'space-between-systems',
      '$spaceBetweenSystems',
      '${kDefaultTheme.spaceBetweenSystems}',
    );
    header.put('glyph-size', '$glyphSize', '${kDefaultTheme.glyphSize}');
    header.put(
      'glyph-multiplier',
      '$glyphMultiplier',
      '${kDefaultTheme.glyphMultiplier}',
    );
    header.put(
      'initial-lines',
      '$initialLines',
      '${kDefaultTheme.initialLines}',
    );

    header.removeAll('base-text-style.');
    if (baseTextStyle != kDefaultTheme.baseTextStyle) {
      final defaults = kDefaultTheme.baseTextStyle.toMap();
      baseTextStyle.toMap().forEach(
        (property, value) => header.put(
          'base-text-style.$property',
          value,
          defaults[property] ?? '',
        ),
      );
    }

    final kDefaultStyles = kDefaultTheme.textStyles;
    textStyles.forEach((name, style) {
      header.removeAll('text-style.$name.');
      if (style == kDefaultStyles[name]) return;
      final defaults = kDefaultTextStyles[name]!.toHeaderDefaults(
        baseTextStyle,
      );
      final properties = style.toMap(kDefaultTextStyles[name]);
      // if (properties.isEmpty) properties['font-variant'] = '';
      properties.forEach(
        (property, value) => header.put(
          'text-style.$name.$property',
          value,
          defaults[property] ?? '',
        ),
      );
    });
  }

  /// Deserializes a theme from header values.
  factory ChantTheme.fromGabcHeader(GabcHeader header) {
    final values = header.toMap();
    final base = <String, dynamic>{};
    values.forEach((key, value) {
      if (key.startsWith('base-text-style.')) {
        base[key.substring('base-text-style.'.length)] = value;
      }
    });
    final baseTextStyle = base.isEmpty
        ? kDefaultBaseTextStyle
        : BaseTextStyle.fromMap(base);

    final styles = <String, Map<String, dynamic>>{};
    values.forEach((key, value) {
      final match = RegExp(r'^text-style\.([a-zA-Z]+)\.([a-zA-Z-]+)$')
          .firstMatch(key);
      if (match == null) return;
      styles.putIfAbsent(match.group(1)!, () => {})[match.group(2)!] = value;
    });

    final initialLines = header
        .readInt('initial-lines', header.readInt('initial-style', 1))
        .clamp(0, 4);

    TextStyleDefinition style(String name) {
      final map = styles[name];
      return map == null
          ? kDefaultTextStyles[name] ?? const TextStyleDefinition()
          : TextStyleDefinition.fromMap(map, kDefaultTextStyles[name]);
    }

    return ChantTheme(
      baseTextStyle: baseTextStyle,
      textColor: header.readColor('text-color', ChantColors.nigric),
      rubricColor: header.readColor('rubric-color', ChantColors.rubric),
      neumeColor: header.readColor('neume-color', ChantColors.nigric),
      negativeFillColor: header.readColor(
        'negative-fill-color',
        const Color(0xFFFFFFFF),
      ),
      staffLineColor: header.readColor('staff-line-color', ChantColors.rubric),
      dividerLineColor: header.readColor(
        'divider-line-color',
        ChantColors.nigric,
      ),
      selectionColor: header.readColor(
        'selection-color',
        ChantColors.caeruleus,
      ),
      minLedgerSeparation: header.readDouble(
        'min-ledger-separation',
        kDefaultMinLedgerSeparation,
      ),
      minSpaceAboveStaff: header.readDouble(
        'min-space-above-staff',
        kDefaultMinSpaceAboveStaff,
      ),
      minSpaceBelowStaff: header.readDouble(
        'min-space-below-staff',
        kDefaultMinSpaceBelowStaff,
      ),
      spaceBetweenSystems: header.readDouble(
        'space-between-systems',
        kDefaultSpaceBetweenSystems,
      ),
      glyphSize: header.readDouble('glyph-size', kDefaultGlyphSize),
      glyphMultiplier: header.readDouble(
        'glyph-multiplier',
        kDefaultGlyphMultiplier,
      ),
      initialLines: initialLines,
      supertitle: style('supertitle'),
      title: style('title'),
      subtitle: style('subtitle'),
      leftRight: style('leftRight'),
      annotation: style('annotation'),
      dropCap: style('dropCap'),
      aboveLine: style('al'),
      choralSign: style('choralSign'),
      lyric: style('lyric'),
      translation: style('translation'),
    );
  }

  static final kDefaultTheme = ChantTheme();
}

const double kDefaultMinLedgerSeparation = 2;
const double kDefaultMinSpaceAboveStaff = 2;
const double kDefaultMinSpaceBelowStaff = 1;
const double kDefaultSpaceBetweenSystems = 1.5;
const double kDefaultGlyphSize = 1.0 / 16.0;
const double kDefaultGlyphMultiplier = 1.0;
const int kDefaultInitialLines = 1;

const kDefaultBaseTextStyle = BaseTextStyle(
  font:
      "'Palatino Linotype', Palatino, 'URW Palladio L', 'Book Antiqua', serif",
  size: Scalar(12, .points),
  fontWeight: FontWeight.normal,
  fontStyle: FontStyle.normal,
  features: [],
);

class ChantColors {
  /// Standard color for texts to read.
  static const Color nigric = Color(0xFF000000);

  /// Standart color for texts to obey.
  static const Color rubric = Color(0xFFDD0000);

  /// Selection highlight
  static const Color caeruleus = Color(0xFF007BA7);
}

final Map<String, TextStyleDefinition> kDefaultTextStyles = const {
  'supertitle': TextStyleDefinition(size: RelativeFontSize(7 / 6)),
  'title': TextStyleDefinition(size: RelativeFontSize(3 / 2)),
  'subtitle': TextStyleDefinition(),
  'leftRight': TextStyleDefinition(size: RelativeFontSize(0.9)),
  'annotation': TextStyleDefinition(size: RelativeFontSize(2 / 3)),
  'dropCap': TextStyleDefinition(size: RelativeFontSize(4)),
  'al': TextStyleDefinition(fontStyle: FontStyle.italic),
  'choralSign': TextStyleDefinition(size: StaffIntervalFontSize(1.5)),
  'lyric': TextStyleDefinition(size: RelativeFontSize(0.9)),
  'translation': TextStyleDefinition(
    size: RelativeFontSize(0.75),
    fontStyle: FontStyle.italic,
  ),
};
