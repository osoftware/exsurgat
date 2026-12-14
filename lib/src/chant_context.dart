import 'dart:ui';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:xml/xml.dart';

import 'chant_theme.dart';
import 'drawing.dart';
import 'elements/brace_point.dart';
import 'elements/notation/chant_notation_element.dart';
import 'elements/notation/clefs/clef.dart';
import 'elements/notation/neumes/neume.dart';
import 'elements/text/lyric.dart';
import 'elements/text/text_element.dart';
import 'glyphs.dart';
import 'language.dart';
import 'quick_svg.dart';
import 'text_measurement_cache.dart';
import 'text_measurer.dart';

/// [ChantContext] manages theming and internal state necessary for layout and rendering.
class ChantContext {
  /// Creates a new rendering context.
  /// * [textMeasuringStrategy] is used for layouting text.
  ///   For export to SVG, pick [TextMeasuringStrategy.svg],
  ///   otherwise use [TextMeasuringStrategy.canvas].
  /// * [stylingMode] alters how styles are applied in SVG.
  ///   For copact output, pick [StylingMode.css].
  ///   For wider compatibility, choose [StylingMode.attributes].
  /// * [theme] can provide custom styling.
  ChantContext({
    TextMeasuringStrategy textMeasuringStrategy = TextMeasuringStrategy.canvas,
    this.stylingMode = StylingMode.css,
    ChantTheme? theme,
  }) : textMeasurer = TextMeasurer.create(textMeasuringStrategy),
       defsNode = QuickSvg.createNode('defs') {
    specialCharProperties.addAll({'class': 'rubric'});
    specialCharText = (c) => c;

    fontStyleDictionary.addAll({
      'b': {'font-weight': FontWeight.bold},
      'i': {'font-style': FontStyle.italic},
      'u': {'text-decoration': 'underline'},
      'ul': {'text-decoration': 'underline'},
      'c': {'class': 'rubric'},
      'sc': {
        'font-variant': [FontFeature('smcp')],
      },
      'tt': {
        'font-family': switch (defaultTargetPlatform) {
          .windows => 'Consolas',
          .macOS => 'Menlo',
          _ => 'monospace',
        },
      },
      'v': {},
      'e': {
        'font-style': FontStyle.italic,
        'font-size': FontSize.relative(0.9),
      },
    });

    textStyles['dropCap'] ??= {};
    textStyles['dropCap']!['padding'] = 1;
    textStyles['annotation'] ??= {};
    textStyles['annotation']!['padding'] = 1;

    glyphPunctumWidth = glyphs[GlyphCode.punctumQuadratum]!.bounds.width;
    glyphPunctumHeight = glyphs[GlyphCode.punctumQuadratum]!.bounds.height;

    activeClef = null;

    setMergeAnnotationWithTextLeft(true);

    this.theme = theme ?? ChantTheme();
  }

  late ChantTheme _theme;
  ChantTheme get theme => _theme;
  set theme(ChantTheme value) {
    _theme = value;
    _setRubricColor(_theme.rubricColor);
    setGlyphScaling(_theme.glyphSize, _theme.glyphMultiplier);
  }

  StylingMode stylingMode;
  final Map<String, dynamic> fontDictionary = {};
  int staffLineCount = 4;
  late TextMeasurer textMeasurer;
  final Map<String, dynamic> defs = {};
  final List<SvgTreeNode Function()> makeDefs = [];
  late final XmlElement defsNode;

  /// Contains effective style descriptors computed from [theme].
  final Map<String, Map<String, dynamic>> textStyles = {};
  final Map<String, dynamic> specialCharProperties = {};
  String textBeforeSpecialChar = '';
  String textAfterSpecialChar = '.';
  final Map<String, String> specialCharMap = {
    '℣': 'v',
    '℟': 'r',
    '+': '+',
    '*': '*',
  };

  /// Default display values for Gregorio's generic `<sp>` specials.
  ///
  /// Specials already drawn by the parser, including ligatures, accented
  /// vowels, `A/`, `R/`, `V/`, and `~`, are not included here.
  final Map<String, String> specials = {
    '*': '*',
    '+': '†',
    '-': '',
    '\\': '\\',
    '&': '&',
    '#': '#',
    '_': '_',
    '%': '%',
    'ot': '⁀',
    'ut': '‿',
    'dt': '⁀‿',
  };
  final Map<String, dynamic> plusProperties = {};
  final Map<String, dynamic> asteriskProperties = {};
  late String Function(String char) specialCharText;
  final Map<String, Map<String, dynamic>> fontStyleDictionary = {};
  final Map<String, String> markupSymbolDictionary = {
    '*': 'b',
    '_': 'i',
    '^': 'c',
    '%': 'sc',
  };

  late double glyphPunctumWidth;
  late double glyphPunctumHeight;
  double maxExtraSpaceInStaffIntervals = 0.5;
  Clef? activeClef;

  Language defaultLanguage = Latin();
  String syllableConnector = '-';
  bool scaleDefs = true;
  double glyphScaling = 1.0;
  double _glyphMultiplier = 1.0;

  /// The glyph scale relative to the staff scale.
  double get glyphMultiplier => _glyphMultiplier;

  double staffInterval = 0;
  double staffLineWeight = 0;
  double neumeLineWeight = 0;
  double dividerLineWeight = 0;
  double episemaLineWeight = 0;
  double intraNeumeSpacing = 0;
  double interSyllabicMultiplier = 2.5;
  double accidentalSpaceMultiplier = 2;
  double interVerbalMultiplier = 1;
  bool drawGuides = false;
  bool drawDebuggingBounds = false;
  bool setFontFamilyAttributes = false;
  List<ChantNotationElement> notations = [];
  int currNotationIndex = -1;
  int minSyllablesLastLine = 0;
  int minNotesLastLine = 0;
  double condensingTolerance = 0.3;
  bool autoColor = true;
  bool useExtraTextOnly = true;
  String noteIdPrefix = 'note-';
  double hyphenWidth = 0;
  double minLyricWordSpacing = 1.0;
  List<dynamic> Function(List<List<TextSpan>> annotationSpans)?
  mergeAnnotationWithTextLeft;
  Map<String, dynamic> extraTextStyle = {};
  bool editable = false;
  bool startExtraTextOnlyFromFirst = false;

  /// Whether chant lines cache their rendered output as `ui.Picture`s.
  ///
  /// When enabled, each [ChantLine] records its drawing into a picture and
  /// replays it on subsequent frames unless its paint state (selection,
  /// highlight, insertion cursor/preview) changed. This makes repaints
  /// during tool hovering and pan/zoom cheap. Only affects canvas drawing;
  /// SVG generation is unaffected.
  bool usePictureCache = true;

  /// Monotonic counter bumped whenever the score's layout-affecting state
  /// changes. Chant lines include this in their picture-cache signature so
  /// cached pictures are discarded after any relayout.
  int layoutEpoch = 0;

  /// The revision of the text cache for this context.
  int textCacheEpoch = 0;

  /// Cached text measurements for this context.
  final TextMeasurementCache textMeasurementCache = TextMeasurementCache();

  /// Clears text measurements and invalidates cached text rendering.
  ///
  /// Call this after loading fonts outside Flutter's system font notifications.
  /// Relayout the score afterwards to refresh existing bounds and line breaks.
  void clearTextCache() {
    textMeasurementCache.clear();
    textCacheEpoch++;
    layoutEpoch++;
  }

  late Canvas canvas;

  BracePoint? lastStartBrace;

  int convertStaffPositionToSymmetric(int staffPosition) =>
      staffPosition - staffLineCount;

  int convertSymmetricStaffPosition(int staffPositionSymmetric) =>
      staffPositionSymmetric + staffLineCount;

  void _setStyles(ChantTheme theme) {
    for (final entry in theme.textStyles.entries) {
      final textStyle = textStyles[entry.key] ?? <String, dynamic>{};
      textStyle['size'] =
          entry.value.size?.resolve(
            theme.baseTextStyle.size.deviceIndependent,
            this,
          ) ??
          theme.baseTextStyle.size.deviceIndependent;
      textStyle['font'] = entry.value.font ?? theme.baseTextStyle.font;
      textStyle['font-weight'] =
          entry.value.fontWeight ?? theme.baseTextStyle.fontWeight;
      textStyle['font-style'] =
          entry.value.fontStyle ?? theme.baseTextStyle.fontStyle;
      textStyle['font-variant'] =
          entry.value.features ?? theme.baseTextStyle.features;
      textStyle['fill'] = entry.value.color;

      textStyles[entry.key] = textStyle;
    }
  }

  set textMeasuringStrategy(TextMeasuringStrategy strategy) {
    textMeasurer = TextMeasurer.create(strategy);
  }

  void _setRubricColor(Color color) {
    specialCharProperties['fill'] = color;
    fontStyleDictionary['c']?['fill'] = color;
  }

  void setMergeAnnotationWithTextLeft(bool merge) {
    mergeAnnotationWithTextLeft = merge ? __mergeAnnotationWithTextLeft : null;
  }

  void setScaleDefs(bool scaleDefs) {
    final scaled = scaleDefs;
    if (this.scaleDefs != scaled) {
      this.scaleDefs = scaled;
      _rebuildGlyphDefinitions();
    }
  }

  /// Creates CSS stylesheet for text elements.
  ///
  /// Used when [stylingMode] is [StylingMode.css].
  String createStyleCss() {
    final buffer = StringBuffer();
    for (final entry in theme.textStyles.entries) {
      final style = textStyles[entry.key] ?? {};
      final cssClass = entry.key;
      final color = (style['color'] as Color? ?? theme.textColor).toSvgString();
      final font = style['font'] ?? 'serif';
      final size = style['size'] ?? 16;
      buffer.writeln(
        '.$cssClass { fill:$color; font-family:$font; font-size:${size}px; font-kerning:normal; }',
      );
    }
    buffer.writeln(".note, .clef { fill: ${theme.neumeColor.toSvgString()} }");

    return buffer.toString();
  }

  XmlElement createStyleNode() {
    return QuickSvg.createNode('style', {}, createStyleCss());
  }

  SvgTreeNode createStyleTree() {
    return QuickSvg.createSvgTree(
      'style',
      <String, dynamic>{},
      createStyleCss(),
    );
  }

  String createStyle() => '<style>${createStyleCss()}</style>';

  /// Measures the width of the syllable connector for the current [theme].
  void updateHyphenWidth() {
    final hyphen = Lyric(this, syllableConnector, LyricType.singleSyllable);
    final multiplier =
        minLyricWordSpacing /
        (hyphenWidth == 0 ? minLyricWordSpacing : hyphenWidth);
    hyphenWidth = hyphen.bounds.width == 0 ? 1.0 : hyphen.bounds.width;
    minLyricWordSpacing = multiplier * hyphenWidth;
  }

  /// Sets the size of the staff and indirectly size of neumes.
  void setStaffHeight(double staffHeight, [double? glyphMultiplier]) {
    setGlyphScaling(staffHeight / 600, glyphMultiplier);
  }

  /// Sets the size of the neumes as a [scale] factor of Punctum width.
  ///
  /// Indirectly affects the height of the staff.
  void setGlyphScaling(double scale, [double? glyphMultiplier]) {
    clearTextCache();
    final multiplier = glyphMultiplier ?? theme.glyphMultiplier;
    _glyphMultiplier = multiplier;
    glyphScaling = scale * multiplier;
    staffInterval = glyphPunctumWidth * scale;
    staffLineWeight = (5 * staffInterval / 8).ceil() / 5;
    neumeLineWeight = staffLineWeight;
    dividerLineWeight = neumeLineWeight;
    episemaLineWeight = neumeLineWeight * 1.25;
    intraNeumeSpacing = staffInterval / 2.0;

    _setStyles(theme);
    _rebuildGlyphDefinitions();
  }

  void _rebuildGlyphDefinitions() {
    defsNode.children.clear();
    for (final entry in glyphs.entries) {
      final code = entry.key.code;
      if (!defs.containsKey(code)) continue;
      final props = {
        'id': code,
        'class': 'glyph',
        if (scaleDefs) 'transform': 'scale($glyphScaling)',
      };
      defs[code] = QuickSvg.createFragment(
        'g',
        props,
        QuickSvg.svgFragmentForGlyph(
          entry.value,
          negativeFillColor: theme.negativeFillColor.toSvgString(),
        ),
      );
      defsNode.children.add(
        QuickSvg.createNode(
          'g',
          props,
          QuickSvg.nodesForGlyph(
            entry.value,
            QuickSvg.createNode,
            negativeFillColor: theme.negativeFillColor.toSvgString(),
          ),
        ),
      );
    }
  }

  double calculateHeightFromStaffPosition(num staffPosition) =>
      -staffPosition * staffInterval;

  /// Scans [notations] for the next element of [Neume] type.
  Neume? findNextNeume() {
    if (currNotationIndex < 0) {
      throw StateError(
        'findNextNeume() called without a valid currNotationIndex set',
      );
    }

    for (int i = currNotationIndex + 1; i < (notations.length); i++) {
      final notation = notations[i];
      if (notation is Neume && !notation.hasNoWidth) {
        return notation;
      }
    }

    return null;
  }

  /// Attaches the canvas on which the chant will be painted.
  void attachCanvas(Canvas canvas) {
    this.canvas = canvas;
  }
}

final TextSpan __connectorSpan = TextSpan(' • ', [], []);

List<TextSpan> __mergeAnnotationWithTextLeft(
  List<List<TextSpan>> annotationSpans,
) {
  var result = <TextSpan>[];
  for (final spans in annotationSpans) {
    if (result.isNotEmpty) {
      if (spans.isNotEmpty) {
        result.add(__connectorSpan);
        result.addAll(spans);
      }
    } else if (spans.isNotEmpty) {
      result.addAll(spans);
    }
  }
  return result;
}

enum MarkingPositionHint { defaultHint, above, below }
