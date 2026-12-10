import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show PaintingBinding;

import 'chant_context.dart';
import 'chant_theme.dart';
import 'core.dart';
import 'elements/text/text_element.dart';
import 'text_measurement_key.dart';

int _fontGeneration = 0;
bool _listeningForFonts = false;

/// The current generation of the system font collection.
int get textFontGeneration {
  if (!_listeningForFonts) {
    try {
      PaintingBinding.instance.systemFonts.addListener(() => _fontGeneration++);
      _listeningForFonts = true;
    } on AssertionError {
      // Measurement can also be used before Flutter initializes its binding.
    } on TypeError {
      // Retry after a binding becomes available.
    }
  }
  return _fontGeneration;
}

/// Snapshots the inputs used to construct a paragraph's text style.
List<Object?> textStyleCacheValues(
  Map<String, dynamic> props,
  ChantContext ctxt,
  double? resize,
) {
  final size = props['font-size'] ?? props['base-font-size'];
  final resolvedSize = size is FontSize
      ? size.resolve((props['base-font-size'] as num).toDouble(), ctxt)
      : (size as num).toDouble();
  final features = props['font-variant'] as List<ui.FontFeature>?;
  return [
    resolvedSize,
    resize,
    props['font-family'] ?? props['base-font-family'],
    props['font-style'],
    props['font-weight'],
    props['fill'] ?? ctxt.theme.textColor,
    props['text-decoration'],
    props['line-height'],
    features?.length,
    ...?features,
  ];
}

Rect _cachedBounds(
  TextElement element,
  ChantContext ctxt,
  int? length,
  bool lastLineOnly,
  TextMeasuringStrategy strategy,
  Rect Function() measure,
) {
  final cache = ctxt.textMeasurementCache;
  final generation = textFontGeneration;
  if (cache.fontGeneration != generation) {
    cache.bounds.clear();
    cache.fontGeneration = generation;
  }
  final style = ctxt.textStyles[element.cssClass]!;
  final extra = element.getExtraStyleProperties(ctxt);
  final values = <Object?>[
    strategy,
    length,
    lastLineOnly,
    element.textAnchor,
    _parseCssLength(extra['textLength']),
    element.spans.length,
  ];
  var consumed = 0;
  for (final span in element.spans) {
    final text = span.text.slice(0, length == null ? null : length - consumed);
    final props = {
      'base-font-family': style['font'],
      'base-font-size': style['size'],
      ...style,
      ...extra,
      ...span.properties,
    };
    values.addAll([
      text,
      span.newLine,
      ...textStyleCacheValues(props, ctxt, element.resize),
    ]);
    consumed += text.length;
    if (consumed == length) break;
  }
  final key = TextMeasurementKey(values);
  final hit = cache.bounds[key];
  if (hit != null) return hit;
  final result = measure();
  if (cache.bounds.length >= 20000) cache.bounds.clear();
  cache.bounds[key] = result;
  return result;
}

enum TextMeasuringStrategy {
  /// Measuring strategy that makes sense when positioning elements for SVG export.
  svg,

  /// Measuring strategy that makes sense when rendering on Flutter Canvas.
  canvas,
}

enum TextBoundsAlign { top, baseline }

/// Measures a rectangle that a specific text element would occupy.
abstract class TextMeasurer {
  const TextMeasurer();

  factory TextMeasurer.create(TextMeasuringStrategy strategy) {
    return switch (strategy) {
      TextMeasuringStrategy.canvas => CanvasTextMeasurerStrategy(),
      TextMeasuringStrategy.svg => SvgTextMeasurerStrategy(),
    };
  }

  /// Whether the text is rendered aligned to text baseline (like in SVG) or
  /// to top of the box (like in Flutter Canvas).
  TextBoundsAlign get align;

  /// Returns width of [textElement] substring limited to [length].
  ///
  /// If [lastLineOnly] is true, measures only substring's final visual line.
  double measureSubstring(
    TextElement textElement,
    ChantContext ctxt, [
    int? length,
    bool lastLineOnly = false,
  ]) {
    if (length == 0) return 0;
    return measureTextBounds(textElement, ctxt, length, lastLineOnly).width;
  }

  /// Returns bounds of [textElement] substring limited to [length].
  ///
  /// If [lastLineOnly] is true, measures only substring's final visual line.
  Rect measureTextBounds(
    TextElement textElement,
    ChantContext ctxt, [
    int? length,
    bool lastLineOnly = false,
  ]);

  /// Returns M-height of a given text element.
  double measureMHeight(TextElement textElement, ChantContext ctxt) {
    final style = ctxt.textStyles[textElement.cssClass]!;
    final paragraph = textElement.spans.first.buildParagraph(
      ctxt,
      {
        'base-font-family': style['font'],
        'base-font-size': style['size'],
        ...style,
        ...textElement.getExtraStyleProperties(ctxt),
        ...textElement.spans.first.properties,
        'line-height': 1.0,
      },
      ui.TextAlign.start,
      textElement.resize,
    )..layout(ui.ParagraphConstraints(width: double.infinity));
    textElement.spans.first.invalidateParagraphLayout();
    final metrics = paragraph.getLineMetricsAt(0)!;
    return metrics.ascent;
  }

  /// Returns width of [textElement] substring from [startIndex] to [endIndex].
  double getSubstringWidth(
    TextElement textElement,
    ChantContext ctxt, [
    int? startIndex,
    int? endIndex,
  ]) {
    if (endIndex == null) {
      endIndex = startIndex;
      startIndex = 0;
    }
    if (endIndex != null && endIndex <= (startIndex ?? 0)) return 0;

    final from = measureSubstring(textElement, ctxt, endIndex ?? 0);
    final to = measureSubstring(textElement, ctxt, startIndex ?? 0);
    return from - to;
  }
}

/// Measuring strategy that makes sense when rendering on Flutter Canvas.
final class CanvasTextMeasurerStrategy extends TextMeasurer {
  @override
  TextBoundsAlign get align => .top;

  @override
  Rect measureTextBounds(
    TextElement textElement,
    ChantContext ctxt, [
    int? length,
    bool lastLineOnly = false,
  ]) => _cachedBounds(textElement, ctxt, length, lastLineOnly, .canvas, () {
    if (length == 0) return Rect.fromXYWH(0, 0, 0, 0);

    final firstSpan = lastLineOnly
        ? _lastLineStartSpan(textElement, length)
        : 0;
    int consumed = 0;

    final builder = ui.ParagraphBuilder(ui.ParagraphStyle());

    final style = ctxt.textStyles[textElement.cssClass]!;
    for (var i = 0; i < textElement.spans.length; i++) {
      final span = textElement.spans[i];
      final t = span.text.slice(0, length == null ? null : length - consumed);
      if (i >= firstSpan) {
        final props = {
          'base-font-family': style['font'],
          'base-font-size': style['size'],
          ...style,
          ...textElement.getExtraStyleProperties(ctxt),
          ...span.properties,
        };
        if (i > firstSpan) builder.addText('\n' * span.newLine);
        builder.addTextSpan(ctxt, t, props, textElement.resize);
      }

      consumed += t.length;
      if (consumed == length) break;
    }

    final maxWidth = _parseCssLength(
      textElement.getExtraStyleProperties(ctxt)['textLength'],
    );
    final p = builder.build();
    p.layout(ui.ParagraphConstraints(width: maxWidth));
    if (maxWidth.isInfinite) {
      // now we can read intrinsic width
      p.layout(ui.ParagraphConstraints(width: p.maxIntrinsicWidth));
    }
    late final double width, height;
    width = p.maxIntrinsicWidth;
    height = p.height;

    return Rect.fromXYWH(0, 0, width, height);
  });
}

/// Measuring strategy that makes sense when positioning elements for SVG export.
final class SvgTextMeasurerStrategy extends TextMeasurer {
  @override
  TextBoundsAlign get align => .baseline;

  @override
  Rect measureTextBounds(
    TextElement textElement,
    ChantContext ctxt, [
    int? length,
    bool lastLineOnly = false,
  ]) => _cachedBounds(textElement, ctxt, length, lastLineOnly, .svg, () {
    if (length == 0) return Rect.fromXYWH(0, 0, 0, 0);

    final firstSpan = lastLineOnly
        ? _lastLineStartSpan(textElement, length)
        : 0;
    int consumed = 0;
    Rect? box;
    Rect cur = Rect.fromXYWH(0, 0, 0, 0);
    Rect prev;

    final style = ctxt.textStyles[textElement.cssClass]!;
    for (var i = 0; i < textElement.spans.length; i++) {
      final span = textElement.spans[i];
      prev = cur;
      final t = span.text.slice(0, length == null ? null : length - consumed);
      consumed += t.length;
      if (i < firstSpan) {
        if (consumed == length) break;
        continue;
      }
      final measuredSpan = t == span.text
          ? span
          : TextSpan(t, span.propertyArray, span.activeTags);
      final p = measuredSpan.buildParagraph(
        ctxt,
        {
          'base-font-family': style['font'],
          'base-font-size': style['size'],
          ...style,
          ...textElement.getExtraStyleProperties(ctxt),
          ...span.properties,
        },
        textElement.textAnchor,
        textElement.resize,
      );

      final maxWidth = _parseCssLength(
        textElement.getExtraStyleProperties(ctxt)['textLength'],
      );
      p.layout(ui.ParagraphConstraints(width: maxWidth));
      if (maxWidth.isInfinite) {
        // now we can read intrinsic width
        p.layout(ui.ParagraphConstraints(width: p.maxIntrinsicWidth));
      }
      measuredSpan.invalidateParagraphLayout();
      late final double width, height, baseline;
      if (p.numberOfLines > 0) {
        final metrics = p.getLineMetricsAt(0)!;
        width = metrics.width;
        height = metrics.height + metrics.descent;
        baseline = metrics.baseline;
      } else {
        width = p.maxIntrinsicWidth;
        height = p.height;
        baseline = p.alphabeticBaseline;
      }

      cur = span.newLine > 0
          ? Rect.fromXYWH(0, i == firstSpan ? 0 : prev.bottom, width, height)
          : Rect.fromXYWH(
              prev.right,
              i == firstSpan ? -baseline : (prev.y > 0 ? prev.y : -baseline),
              width,
              height,
            );
      box = i == firstSpan ? cur : (box != null ? box + cur : cur);

      if (consumed == length) break;
    }

    return box ?? cur;
  });
}

int _lastLineStartSpan(TextElement textElement, int? length) {
  var consumed = 0;
  var firstSpan = 0;
  for (var i = 0; i < textElement.spans.length; i++) {
    final span = textElement.spans[i];
    final remaining = length == null ? null : length - consumed;
    final taken = remaining == null || remaining >= span.text.length
        ? span.text.length
        : remaining;
    if (taken > 0 && span.newLine > 0) firstSpan = i;
    consumed += taken;
    if (length != null && consumed >= length) break;
  }
  return firstSpan;
}

extension on ui.ParagraphBuilder {
  void addTextSpan(
    ChantContext ctxt,
    String text,
    Map<String, dynamic> props, [
    double? resize,
  ]) {
    pushStyle(TextSpan.getTextStyle(props, ctxt, resize));
    addText(text);
    pop();
  }
}

double _parseCssLength(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) {
    return double.tryParse(value) ?? double.infinity;
  }
  return double.infinity;
}

extension on String {
  /// Mimics JavaScript's Array.slice.
  String slice(int start, [int? end]) =>
      substring(start, (end ?? 0) > length ? null : end);
}
