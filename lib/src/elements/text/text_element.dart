import 'dart:ui';

import 'package:xml/xml.dart';

import '../../chant_context.dart';
import '../../chant_theme.dart';
import '../../core.dart' as core;
import '../../drawing.dart';
import '../../glyphs.dart' as glyphs;
import '../../language.dart' show addAccent, makeLigature;
import '../../quick_svg.dart';
import '../../text_measurer.dart';
import '../../text_measurement_key.dart';
import '../chant_layout_element.dart';
import 'drop_cap.dart';
import 'lyric.dart';
import 'text_wrap_match.dart';

/// Base class for text elements.
abstract class TextElement extends ChantLayoutElement {
  TextElement({
    required ChantContext ctxt,
    required String text,
    required this.cssClass,
    required this.textAnchor,
    required this.sourceIndex,
    required this.sourceGabc,
  }) : dominantBaseline = 'baseline' {
    generateSpansFromText(ctxt, text);
    recalculateMetrics(ctxt);
  }

  TextAlign textAnchor;
  int sourceIndex;
  String sourceGabc;
  String dominantBaseline = 'baseline';

  late String text;
  late List<TextSpan> spans;
  late TextStyleDefinition textType;
  late String cssClass;
  late int numLines;
  bool? rightAligned;
  bool needsLayout = false;
  DropCap? dropCap;
  bool? forceConnector;
  TextSpan? connectorSpan;
  double? resize;

  late double firstLineMaxWidth;

  String getCssClasses() => cssClass;
  Map<String, dynamic> getExtraStyleProperties(ChantContext ctxt) =>
      ctxt.extraTextStyle;

  /// Parses markup in [text] to fill [spans] with styled [TextSpan]s.
  void generateSpansFromText(ChantContext ctxt, String text) {
    final result = parseSpansFromText(
      ctxt,
      text,
      hasDropCap: dropCap != null,
      includeSourceMappings: false,
    );
    this.text = result.text;
    spans = result.spans;
  }

  /// Parses text without modifying a score element.
  static ParsedTextSpans parseSpansFromText(
    ChantContext ctxt,
    String text, {
    bool hasDropCap = false,
    bool includeSourceMappings = true,
  }) {
    final source = text;
    final sourceOffsets = <int>[];
    if (includeSourceMappings) {
      final normalized = StringBuffer();
      sourceOffsets.add(0);
      var sourceIndex = 0;
      for (final whitespace in RegExp(r'\s+').allMatches(text)) {
        for (var i = sourceIndex; i < whitespace.start; i++) {
          normalized.writeCharCode(text.codeUnitAt(i));
          sourceOffsets.add(i + 1);
        }
        normalized.write(' ');
        sourceOffsets.add(whitespace.end);
        sourceIndex = whitespace.end;
      }
      for (var i = sourceIndex; i < text.length; i++) {
        normalized.writeCharCode(text.codeUnitAt(i));
        sourceOffsets.add(i + 1);
      }
      text = normalized.toString();
    } else {
      text = text.replaceAll(RegExp(r'\s+'), ' ');
    }
    var plainText = '';
    final spans = <TextSpan>[];
    final mappings = <TextSourceMapping>[];
    final markupStack = <MarkupStackFrame>[];
    var visibleOffset = 0;

    void mapText(
      String visible,
      int start,
      int end, [
      bool inVerbatim = false,
    ]) {
      if (!includeSourceMappings || visible.isEmpty) return;
      final literal = text.substring(start, end);
      final frames = [
        for (final frame in markupStack)
          TextSourceFrame(
            tagName: frame.tagName,
            opening: frame.openingText!,
            closing: frame.symbol.isEmpty
                ? '</${frame.tagName}>'
                : frame.symbol,
          ),
        if (inVerbatim)
          const TextSourceFrame(tagName: 'v', opening: '<v>', closing: '</v>'),
      ];
      if (visible == literal) {
        var i = 0;
        for (final rune in visible.runes) {
          final length = rune > 0xffff ? 2 : 1;
          mappings.add(
            TextSourceMapping(
              visibleStart: visibleOffset + i,
              visibleEnd: visibleOffset + i + length,
              sourceStart: sourceOffsets[start + i],
              sourceEnd: sourceOffsets[start + i + length],
              frames: frames,
            ),
          );
          i += length;
        }
      } else {
        mappings.add(
          TextSourceMapping(
            visibleStart: visibleOffset,
            visibleEnd: visibleOffset + visible.length,
            sourceStart: sourceOffsets[start],
            sourceEnd: sourceOffsets[end],
            frames: frames,
          ),
        );
      }
      visibleOffset += visible.length;
    }

    if (text == '*' || text == '+' || text == '†') {
      final List<Map<String, dynamic>> properties = switch (text) {
        '*' => [ctxt.asteriskProperties],
        '+' => [ctxt.plusProperties],
        _ => [],
      };

      final mapped = ctxt.specialCharText(text);
      spans.add(TextSpan(mapped, properties, []));
      mapText(mapped, 0, text.length);
      return ParsedTextSpans(plainText, spans, mappings);
    }

    var spanStartIndex = 0;
    var newLineInNextSpan = 0;
    final newLineSources = <(int, int)>[];

    bool filterFrames(MarkupStackFrame frame, String? symbol) =>
        frame.symbol == symbol;

    void closeSpan(
      String spanText,
      int index, [
      Map<String, dynamic>? extraProperties,
      int? mappedStart,
      int? mappedEnd,
      bool inVerbatim = false,
    ]) {
      if (spanText.isEmpty && !hasDropCap) return;

      plainText += spanText;
      final properties = <Map<String, dynamic>>[];
      for (final frame in markupStack) {
        properties.addAll(frame.propertyArray);
      }
      if (extraProperties != null && extraProperties.isNotEmpty) {
        properties.add(extraProperties);
      }

      final span = TextSpan(
        spanText,
        properties,
        markupStack.map((frame) => frame.tagName).toList(),
        index,
      );
      spans.add(span);
      if (newLineInNextSpan > 0) {
        span.newLine = newLineInNextSpan;
        span.forcedNewLine = newLineInNextSpan;
        newLineInNextSpan = 0;
        for (final (start, end) in newLineSources) {
          mapText('\n', start, end);
        }
        newLineSources.clear();
      }
      final start = mappedStart ?? index;
      mapText(
        spanText,
        start,
        mappedEnd ?? start + spanText.length,
        inVerbatim,
      );
    }

    final markupRegex = RegExp(
      r'(<br/?>)|<v>([\s\S]*?)(?:<\/v>|$)|(\*)(?=\s*\*|[^*]*(?:$|<v>))|(\+)|<sp>(?:(~)|('
      "'"
      r')?([ao]e|[æœaeiouy])|([arv])\/)<\/sp>|([arv])\/\.|([℣℟])\.?|(?:([*_^%])|<(\/)?([bceiuv]|ul|sc|tt|font)(?:\s+(?:family="([^"]+)"|fill="([^"]+)"|class="([^"]+)"))*>)(?=(?:(.+?)(?:\11|<\/\13>))?)|<sp>([^<]*?)<\/sp>',
      caseSensitive: false,
    );
    final vTagRegex = RegExp(
      r"(\\grecross)|\{greextra\}\{([^}]*)\}|\{?(\\?')?(?:\\([ao]e|æœaeiouy))\}?",
      caseSensitive: false,
    );

    var openedAsterisk = false;

    void closeCurrentSpan(RegExpMatch match) {
      closeSpan(text.substring(spanStartIndex, match.start), spanStartIndex);
    }

    String? openingText(RegExpMatch match) => includeSourceMappings
        ? source.substring(sourceOffsets[match.start], sourceOffsets[match.end])
        : null;

    for (final match in markupRegex.allMatches(text)) {
      final newLine = match.group(1);
      final vTag = match.group(2);
      final asterisk = match.group(3);
      final plus = match.group(4);
      final tilde = match.group(5);
      final accent = match.group(6);
      final vowelLigature = match.group(7);
      final specialCharSp = match.group(8);
      final specialCharSlash = match.group(9);
      final specialCharVbar = match.group(10);
      final markupSymbol = match.group(11);
      final closingTag = match.group(12);
      var tagName = match.group(13)?.toLowerCase();
      final family = match.group(14);
      final fill = match.group(15);
      final cssClass = match.group(16);
      final enclosedText = match.group(17);
      final gregorioSpecial = match.group(18);

      final specialChar = specialCharSp ?? specialCharSlash ?? specialCharVbar;

      if (newLine != null) {
        if (match.start > spanStartIndex) {
          closeCurrentSpan(match);
        }
        newLineInNextSpan++;
        newLineSources.add((match.start, match.end));
      } else if (vTag != null) {
        closeCurrentSpan(match);
        var lastIndex = 0;
        var iOffset = 0;
        for (final vMatch in vTagRegex.allMatches(vTag)) {
          final isOnlyToken = vMatch.start == 0 && vMatch.end == vTag.length;
          final tokenStart = isOnlyToken
              ? match.start
              : match.start + 3 + vMatch.start;
          final tokenEnd = isOnlyToken
              ? match.end
              : match.start + 3 + vMatch.end;
          if (lastIndex < vMatch.start) {
            closeSpan(
              vTag.substring(lastIndex, vMatch.start),
              match.start + lastIndex + iOffset,
              null,
              match.start + 3 + lastIndex,
              match.start + 3 + vMatch.start,
              true,
            );
            iOffset = 3; // length of '<v>'
          }
          final grecross = vMatch.group(1);
          var greextra = vMatch.group(2);
          final vAccent = vMatch.group(3);
          final diphthong = vMatch.group(4);
          var char = '';
          if (diphthong != null) {
            char = makeLigature(diphthong);
            if (vAccent != null) char = addAccent(char);
            closeSpan(
              char,
              match.start + vMatch.start + iOffset,
              null,
              tokenStart,
              tokenEnd,
              !isOnlyToken,
            );
          } else {
            if (grecross != null) {
              // grecross is just the command for the Cross:
              // set up greextra so it will get handled with it below:
              greextra = 'Cross';
            }
            char = glyphs.greextraGlyphs[greextra] ?? '';
            if (char.isNotEmpty) {
              closeSpan(
                char,
                match.start + vMatch.start + iOffset,
                {'font-family': 'greextra'},
                tokenStart,
                tokenEnd,
                !isOnlyToken,
              );
            }
          }
          lastIndex = vMatch.end;
          iOffset = 3; // length of '<v>'
        }
        if (lastIndex < vTag.length) {
          closeSpan(
            vTag.substring(lastIndex),
            match.start + lastIndex + iOffset,
            null,
            match.start + 3 + lastIndex,
            match.start + 3 + vTag.length,
            true,
          );
        }
      } else if (asterisk != null) {
        closeCurrentSpan(match);
        // first check if it is just a symbol to close:
        if (markupStack.isNotEmpty && markupStack.last.symbol == asterisk) {
          markupStack.removeLast();
        } else {
          closeSpan(
            ctxt.specialCharText(asterisk),
            match.start,
            ctxt.asteriskProperties,
            match.start,
            match.end,
          );
        }
      } else if (plus != null) {
        closeCurrentSpan(match);
        closeSpan(
          ctxt.specialCharText(plus),
          match.start,
          ctxt.plusProperties,
          match.start,
          match.end,
        );
      } else if (tilde != null) {
        closeCurrentSpan(match);
        closeSpan('∼', match.start, null, match.start, match.end);
      } else if (vowelLigature != null) {
        var vowel = makeLigature(vowelLigature);
        if (accent != null) vowel = addAccent(vowel);
        closeCurrentSpan(match);
        closeSpan(vowel, match.start, null, match.start, match.end);
      } else if (specialChar != null) {
        closeCurrentSpan(match);
        closeSpan(
          ctxt.textBeforeSpecialChar +
              ctxt.specialCharText(specialChar) +
              ctxt.textAfterSpecialChar,
          match.start,
          ctxt.specialCharProperties,
          match.start,
          match.end,
        );
      } else if (gregorioSpecial != null) {
        closeCurrentSpan(match);
        final specialText = ctxt.specials.containsKey(gregorioSpecial)
            ? ctxt.specials[gregorioSpecial]!
            : gregorioSpecial;
        if (specialText == '*') {
          closeSpan(
            ctxt.specialCharText('*'),
            match.start,
            ctxt.asteriskProperties,
            match.start,
            match.end,
          );
        } else if (specialText == '+') {
          closeSpan(
            ctxt.specialCharText('+'),
            match.start,
            ctxt.plusProperties,
            match.start,
            match.end,
          );
        } else {
          closeSpan(specialText, match.start, null, match.start, match.end);
        }
      } else {
        // otherwise we're dealing with matching markup delimeters
        if (markupSymbol == '*') {
          // we are only strict with the asterisk, because there are cases
          // when it needs to be displayed rather than count as a markup
          // symbol
          if (enclosedText != null &&
              RegExp(r'[^\s*]').hasMatch(enclosedText)) {
            openedAsterisk = true;
          } else if (openedAsterisk) {
            openedAsterisk = false;
          } else {
            // actually use the asterisk, since it doesn't have a matching
            // closing asterisk
            continue;
          }
        }
        if (markupSymbol != null) {
          tagName = ctxt.markupSymbolDictionary[markupSymbol];
          if (markupStack.isNotEmpty &&
              markupStack.last.tagName == tagName &&
              markupStack.last.symbol == markupSymbol) {
            closeCurrentSpan(match);
            markupStack.removeLast();
          } else if (markupStack.isNotEmpty &&
              markupStack.last.tagName == tagName) {
            if (closingTag != null) {
              closeCurrentSpan(match);
              markupStack.removeLast();
            }
          } else if (markupStack
              .where((f) => filterFrames(f, markupSymbol))
              .isNotEmpty) {
            // trying to open a recursive group (or forgot to close a previous
            // group). In either case, we just unwind to the previous stack
            // frame
            spanStartIndex = markupStack.last.startIndex;
            markupStack.removeLast();
            continue;
          } else {
            closeCurrentSpan(match);
            if (closingTag != null) {
              // out of order group close:
              final index = markupStack.indexWhere(
                (frame) => frame.tagName == tagName,
              );
              if (index >= 0) {
                markupStack.removeRange(index, index + 1);
              }
            } else {
              // group open
              final extraProperties = <String, dynamic>{};
              if (family != null) extraProperties['font-family'] = family;
              if (fill != null) extraProperties['fill'] = fill;
              if (cssClass != null) extraProperties['class'] = cssClass;
              markupStack.add(
                MarkupStackFrame.createStackFrame(
                  ctxt,
                  tagName!,
                  match.start,
                  extraProperties,
                  markupSymbol,
                  openingText(match),
                ),
              );
            }
          }
        } else if (tagName != null) {
          if (markupStack.isNotEmpty && markupStack.last.tagName == tagName) {
            if (closingTag != null) {
              closeCurrentSpan(match);
              markupStack.removeLast();
            }
          } else if (markupStack
              .where((f) => filterFrames(f, null))
              .isNotEmpty) {
            spanStartIndex = markupStack.last.startIndex;
            markupStack.removeLast();
            continue;
          } else {
            closeCurrentSpan(match);
            if (closingTag != null) {
              final index = markupStack.indexWhere(
                (frame) => frame.tagName == tagName,
              );
              if (index >= 0) {
                markupStack.removeRange(index, index + 1);
              }
            } else {
              final extraProperties = <String, dynamic>{};
              if (family != null) extraProperties['font-family'] = family;
              if (fill != null) extraProperties['fill'] = fill;
              if (cssClass != null) extraProperties['class'] = cssClass;
              markupStack.add(
                MarkupStackFrame.createStackFrame(
                  ctxt,
                  tagName,
                  match.start,
                  extraProperties,
                  '',
                  openingText(match),
                ),
              );
            }
          }
        }
      }

      // advance the start index past the current markup
      spanStartIndex = match.end;
    }

    // if we finished matches, and there is still some text left,
    // or if we haven't generated any spans yet, create one final run
    if (spanStartIndex < text.length || spans.isEmpty) {
      closeSpan(text.substring(spanStartIndex), spanStartIndex);
    }
    return ParsedTextSpans(plainText, spans, mappings);
  }

  double measureSubstring(ChantContext ctxt, [int? length]) =>
      ctxt.textMeasurer.measureSubstring(this, ctxt, length);

  void recalculateMetrics(ChantContext ctxt, [bool resetNewLines = true]) {
    if (resetNewLines) {
      for (final span in spans) {
        span.xOffset = null;
        final wrappedLines = span.newLine - span.forcedNewLine;
        if (wrappedLines > 0) {
          span.text = '${span.wrappedSpace ?? ' ' * wrappedLines}${span.text}';
          span.wrappedSpace = null;
        }
        span.newLine = span.forcedNewLine;
      }
    }

    bounds = bounds.copyWith(x: 0, y: 0);
    origin = core.Point(0, origin.y);

    final bbox = ctxt.textMeasurer.measureTextBounds(this, ctxt);
    bounds = bounds.copyWith(width: bbox.width, height: bbox.height);
    origin = core.Point(-bbox.x, -bbox.y);

    numLines = spans.fold(1, (acc, s) => acc + s.newLine);
  }

  void setMaxWidth(
    ChantContext ctxt,
    double maxWidth, [
    double firstLineMaxWidth = -1,
  ]) {
    if (spans.any((s) => s.newLine > 0)) {
      recalculateMetrics(ctxt);
    }
    if (bounds.width > maxWidth) {
      final percentage = maxWidth / bounds.width;
      if (this is Lyric && percentage >= 0.85) {
        resize = percentage;
      } else {
        if (firstLineMaxWidth < 0) firstLineMaxWidth = maxWidth;
        this.firstLineMaxWidth = firstLineMaxWidth;
        final regex = RegExp(r'\s+|$', multiLine: true);
        final matches = regex
            .allMatches(text)
            .map((match) => TextWrapMatch(match.start, match[0]!))
            .toList();
        if (matches.length > 1 && matches.first.start == 0) {
          matches.removeAt(0);
        }
        if (matches.length > 1 &&
            matches[matches.length - 2].start +
                    matches[matches.length - 2].text.length ==
                text.length) {
          matches.removeLast();
        }
        var position = 0;
        for (var i = 0; i < spans.length; i++) {
          final span = spans[i];
          if (i > 0 && span.newLine > 0) {
            var matchIndex = 0;
            while (matchIndex < matches.length &&
                matches[matchIndex].start + matches[matchIndex].text.length <
                    position) {
              matchIndex++;
            }
            if (matchIndex < matches.length &&
                matches[matchIndex].start <= position) {
              matches[matchIndex].forced = true;
            } else {
              matches.insert(
                matchIndex,
                TextWrapMatch(position, '', forced: true),
              );
            }
          }
          position += span.text.length;
        }
        double max = firstLineMaxWidth;
        var lineStart = 0;
        // Number of characters removed from spans at previous wrapping breaks.
        // Indices into the original text are this many characters later in spans.
        var removed = 0;
        while (lineStart < matches.length) {
          var lineEnd = lineStart;
          while (lineEnd < matches.length - 1 && !matches[lineEnd].forced) {
            lineEnd++;
          }

          // Find first match on this line whose width is too large.
          bool isWider(int index) =>
              ctxt.textMeasurer.measureSubstring(
                this,
                ctxt,
                matches[index].start - removed,
                true,
              ) >
              max;
          var low = lineStart + 1;
          var high = low;
          var step = 1;
          final end = lineEnd + 1;
          while (high < end && !isWider(high)) {
            low = high + 1;
            high += step;
            step *= 2;
          }
          high = high.clamp(0, end);
          while (low < high) {
            final middle = (low + high) ~/ 2;
            if (isWider(middle)) {
              high = middle;
            } else {
              low = middle + 1;
            }
          }
          final index = low;
          if (index > lineEnd) {
            max = maxWidth;
            lineStart = lineEnd + 1;
            continue;
          }

          final lastMatch = matches[index - 1];
          final match = matches[index];
          final breakStart = lastMatch.start - removed;
          final breakEnd = breakStart + lastMatch.text.length;
          var spanIndex = 0;
          var length = 0;
          while (spanIndex < spans.length - 1 &&
              length + spans[spanIndex].text.length <= breakStart) {
            length += spans[spanIndex++].text.length;
          }

          final splitSpan = spans[spanIndex];
          final textLeft = splitSpan.text.substring(
            0,
            (breakStart - length).clamp(0, splitSpan.text.length).toInt(),
          );
          var endSpanIndex = spanIndex;
          while (endSpanIndex < spans.length - 1 &&
              length + spans[endSpanIndex].text.length < breakEnd) {
            length += spans[endSpanIndex++].text.length;
          }
          final endSpan = spans[endSpanIndex];
          final nextSpan = endSpanIndex + 1 < spans.length
              ? spans[endSpanIndex + 1]
              : null;
          final textRight = endSpan.text.substring(
            (breakEnd - length).clamp(0, endSpan.text.length).toInt(),
          );

          rightAligned =
              max == firstLineMaxWidth && firstLineMaxWidth != maxWidth;
          removed += lastMatch.text.length;
          final newSpans = <TextSpan>[];
          if (textLeft.isNotEmpty) {
            final leftSpan = TextSpan(
              textLeft,
              splitSpan.propertyArray,
              splitSpan.activeTags,
              splitSpan.index,
              {'newLine': splitSpan.newLine},
            );
            leftSpan.forcedNewLine = splitSpan.forcedNewLine;
            leftSpan.wrappedSpace = splitSpan.wrappedSpace;
            newSpans.add(leftSpan);
          }
          if (textRight.isNotEmpty) {
            final rightSpan = TextSpan(
              textRight,
              endSpan.propertyArray,
              endSpan.activeTags,
              endSpan.index,
              {
                'newLine': endSpan.forcedNewLine > 0
                    ? endSpan.forcedNewLine
                    : 1,
              },
            );
            rightSpan.forcedNewLine = endSpan.forcedNewLine;
            rightSpan.wrappedSpace = lastMatch.text;
            newSpans.add(rightSpan);
          } else if (nextSpan != null) {
            nextSpan.newLine = nextSpan.forcedNewLine > 0
                ? nextSpan.forcedNewLine
                : 1;
            nextSpan.wrappedSpace = lastMatch.text;
          }
          spans.replaceRange(spanIndex, endSpanIndex + 1, newSpans);
          needsLayout = true;

          max = maxWidth;
          if (match.start == text.length ||
              measureSubstring(ctxt) <= maxWidth) {
            break;
          }
          // The too-wide match starts the next line, so it remains eligible.
          lineStart = index;
        }
      }
      recalculateMetrics(ctxt, false);
    }
  }

  Map<String, dynamic> getSvgProps() {
    return {
      'data-source-index': sourceIndex,
      'x': bounds.x,
      'y': bounds.y,
      'class': getCssClasses().trim(),
      'text-anchor': switch (textAnchor) {
        .center => 'middle',
        _ => textAnchor.name,
      },
    };
  }

  Map<String, dynamic> getSpanOptions(
    TextSpan span,
    ChantContext ctxt, [
    bool useStyleObject = false,
  ]) {
    final options = <String, dynamic>{
      'data-source-index': span.index,
      'class': span.properties['class'],
      'style': useStyleObject
          ? span.properties
          : getCssForProperties(span.properties),
    };
    if (span.newLine > 0) {
      final xOffset = span.xOffset ?? 0.0;
      options['dy'] = '${1.1 * span.newLine}em';
      options['x'] = bounds.x + xOffset;
    } else if (span.xOffset != null) {
      options['x'] = bounds.x + span.xOffset!;
    }
    if (span.properties.containsKey('textLength')) {
      options['textLength'] = span.properties['textLength'];
      options['lengthAdjust'] = 'spacingAndGlyphs';
      options['y'] = bounds.y;
    }
    if (resize != null) {
      options['font-size'] =
          span.properties['font-size'] ??
          ctxt.textStyles[cssClass]!['size'] * resize!;
    }
    return options;
  }

  @override
  XmlElement createSvgNode(ChantContext ctxt, [ChantLayoutElement? source]) {
    final options = getSvgProps();
    final extraStyleProperties = getExtraStyleProperties(ctxt);
    if (extraStyleProperties['class'] != null) {
      options['class'] = '${extraStyleProperties['class']} ${options['class']}';
    }
    if (ctxt.stylingMode == .attributes) {
      final ts = ctxt.textStyles;
      options.addAll({
        for (final c in (options['class'] as String).split(" "))
          if (ts.containsKey(c)) ...{
            'fill': (ts[c]!['color'] as Color? ?? ctxt.theme.textColor)
                .toSvgString(),
            'font-family': ts[c]!['font'] ?? 'serif',
            'font-size': ts[c]!['size'] ?? 16,
          },
        for (final e in extraStyleProperties.entries)
          e.key: e.value is Color ? (e.value as Color).toSvgString() : e.value,
      });
    } else {
      options['style'] = getCssForProperties(extraStyleProperties);
    }
    return QuickSvg.createNode('text', options, [
      for (final span in spans)
        QuickSvg.createNode('tspan', getSpanOptions(span, ctxt), span.text),
    ]);
  }

  @override
  SvgTreeNode createSvgTree(ChantContext ctxt, [ChantLayoutElement? source]) {
    final spansTree = spans
        .map(
          (span) => QuickSvg.createSvgTree(
            'tspan',
            getSpanOptions(span, ctxt, true),
            span.text,
          ),
        )
        .toList();
    final options = getSvgProps();
    final extraStyleProperties = getExtraStyleProperties(ctxt);
    options['style'] = extraStyleProperties;
    if (extraStyleProperties['class'] != null) {
      options['class'] = '${extraStyleProperties['class']} ${options['class']}';
    }
    return QuickSvg.createSvgTree('text', options, spansTree);
  }

  @override
  void draw(ChantContext ctxt) {
    final canvas = ctxt.canvas;
    double translateWidth = 0.0;
    final alignOffset = switch (textAnchor) {
      .center => bounds.width / 2,
      .right || .end => bounds.width,
      _ => 0,
    };

    canvas.save();

    final style = ctxt.textStyles[cssClass]!;
    final properties = <String, dynamic>{
      ...getExtraStyleProperties(ctxt),
      'base-font-family': style['font'],
      'base-font-size': style['size'],
      'font-weight': ?style['font-weight'],
      'font-style': ?style['font-style'],
      'font-variant': style['font-variant'],
      'fill': ?style['fill'],
    };
    final highlightOverride = {
      if (selected || highlight != null)
        'fill': highlight ?? ctxt.theme.selectionColor,
    };
    for (final span in spans) {
      final xOffset = span.xOffset ?? 0.0;
      if (span.newLine > 0) {
        canvas.translate(
          translateWidth + xOffset,
          style['size'] * span.newLine,
        );
        translateWidth = -xOffset;
      } else if (xOffset != 0.0) {
        canvas.translate(translateWidth + xOffset, 0);
        translateWidth = -xOffset;
      }

      final paragraph = span.buildParagraph(
        ctxt,
        {...properties, ...span.properties, ...highlightOverride},
        .start,
        resize,
      );
      // Re-layout only when the constraint width changed; the paragraph
      // itself is cached on the span and reused across frames.
      if (span._lastLayoutWidth != bounds.width) {
        paragraph.layout(ParagraphConstraints(width: bounds.width));
        span._lastLayoutWidth = bounds.width;
      }
      canvas.drawParagraph(paragraph, Offset(bounds.x - alignOffset, bounds.y));

      final metricsWidth = paragraph.maxIntrinsicWidth;
      translateWidth -= metricsWidth;
      canvas.translate(metricsWidth, 0);
    }
    canvas.restore();
  }

  @override
  core.Rect get boundsForHitTest => switch (textAnchor) {
    .center => bounds.copyWith(x: bounds.x - bounds.width / 2),
    .end => bounds.copyWith(x: bounds.x - bounds.width),
    _ => bounds,
  };

  String toGabcString() => spans.map((s) => s.toGabcString()).join('');
}

/// The text and spans produced by the chant markup parser.
class ParsedTextSpans {
  const ParsedTextSpans(this.text, this.spans, this.sourceMappings);

  /// The value assigned to [TextElement.text] by the existing parser.
  final String text;
  final List<TextSpan> spans;

  /// Source intervals for visible UTF-16 ranges, in display order.
  ///
  /// A transformed character may cover several source code units, and a
  /// source token may produce several visible code units.
  final List<TextSourceMapping> sourceMappings;

  /// The text represented by the spans, including explicit line breaks.
  String get visibleText =>
      spans.map((span) => '${'\n' * span.newLine}${span.text}').join();
}

/// Correspondence between one visible text interval and its source interval.
class TextSourceMapping {
  const TextSourceMapping({
    required this.visibleStart,
    required this.visibleEnd,
    required this.sourceStart,
    required this.sourceEnd,
    required this.frames,
  });

  final int visibleStart;
  final int visibleEnd;
  final int sourceStart;
  final int sourceEnd;
  final List<TextSourceFrame> frames;
}

/// Markup enclosing a mapped source interval, from outermost to innermost.
class TextSourceFrame {
  const TextSourceFrame({
    required this.tagName,
    required this.opening,
    required this.closing,
  });

  final String tagName;
  final String opening;
  final String closing;
}

/// Resolves the text fill used by canvas and editable text rendering.
Color resolveTextFill(Object? fill, Color fallback) => switch (fill) {
  null => fallback,
  Color color => color,
  String color =>
    parseColor(color) ?? (throw FormatException('Unsupported color: $color')),
  _ => throw ArgumentError.value(fill, 'fill', 'Expected a color'),
};

/// A chunk of [TextElement] with uniform text style.
class TextSpan {
  String _text;

  /// The text content of this span.
  ///
  /// Mutating this invalidates the cached [Paragraph] built by
  /// [buildParagraph], so the next draw rebuilds it.
  String get text => _text;
  set text(String value) {
    if (value == _text) return;
    _text = value;
    _cachedParagraph = null;
    _cachedParagraphKey = null;
    _lastLayoutWidth = -1;
  }

  /// Cached paragraph from the last [buildParagraph] call, plus the key it
  /// was built with. Text drawing happens every frame (hover, pan/zoom),
  /// but the built paragraph only depends on the text and its style inputs,
  /// so it is reused across frames and rebuilt only when they change.
  Paragraph? _cachedParagraph;
  Object? _cachedParagraphKey;

  /// Width the cached paragraph was last laid out with.
  double _lastLayoutWidth = -1;

  /// Marks a cached paragraph as needing layout before drawing.
  void invalidateParagraphLayout() {
    _lastLayoutWidth = -1;
  }

  TextSpan(
    String text,
    this.propertyArray,
    this.activeTags, [
    this.index = 0,
    Map<String, dynamic>? extraProps,
  ]) : _text = text {
    if (extraProps != null) {
      xOffset = extraProps['xOffset'] as double?;
      newLine = extraProps['newLine'];
      forcedNewLine = extraProps['forcedNewLine'] ?? 0;
    }
  }

  final List<Map<String, dynamic>> propertyArray;
  final List<String> activeTags;
  final int index;
  double? xOffset;
  int newLine = 0;
  int forcedNewLine = 0;

  /// Whitespace removed at a soft wrap, restored when wrapping is recalculated.
  String? wrappedSpace;

  Map<String, dynamic> get properties {
    final result = <String, dynamic>{};
    for (final props in propertyArray) {
      result.addAll(props);
    }
    if (xOffset != null) result['xOffset'] = xOffset;
    if (newLine > 0) result['newLine'] = newLine;
    return result;
  }

  /// Create a deep copy of this span.
  TextSpan clone() {
    final result = TextSpan(
      _text,
      List<Map<String, dynamic>>.from(propertyArray),
      List<String>.from(activeTags),
      index,
    );
    result.xOffset = xOffset;
    result.newLine = newLine;
    result.forcedNewLine = forcedNewLine;
    result.wrappedSpace = wrappedSpace;
    return result;
  }

  /// Builds and caches the [Paragraph] for this span.
  Paragraph buildParagraph(
    ChantContext ctxt,
    Map<String, dynamic> extraProps,
    TextAlign textAlign, [
    double? resize,
  ]) {
    // The paragraph depends only on the text and its style inputs; cache it
    // so repeated draws (hover, pan/zoom) skip ParagraphBuilder entirely.
    final key = TextMeasurementKey([
      ctxt,
      ctxt.textCacheEpoch,
      textFontGeneration,
      _text,
      textAlign,
      ...textStyleCacheValues(extraProps, ctxt, resize),
    ]);
    final cached = _cachedParagraph;
    if (cached != null && _cachedParagraphKey == key) return cached;

    final builder =
        ParagraphBuilder(
            ParagraphStyle(
              textAlign: textAlign,
              textDirection: TextDirection.ltr,
            ),
          )
          ..pushStyle(getTextStyle(extraProps, ctxt, resize))
          ..addText(_text);

    final paragraph = builder.build();
    _cachedParagraph = paragraph;
    _cachedParagraphKey = key;
    // A freshly built paragraph has never been laid out; force the next
    // draw to run layout before drawParagraph (which asserts _needsLayout).
    _lastLayoutWidth = -1;
    return paragraph;
  }

  /// Computes the effective [TextStyle] for given CSS-ish styling [props].
  static TextStyle getTextStyle(
    Map<String, dynamic> props,
    ChantContext ctxt,
    double? resize,
  ) {
    final size = props['font-size'] ?? props['base-font-size'];
    final fontSize = size is FontSize
        ? size.resolve((props['base-font-size'] as num).toDouble(), ctxt)
        : (size as num).toDouble();
    final fontFamily = parseFontFallback(
      props['font-family'] ?? props['base-font-family'],
    );
    return TextStyle(
      color: resolveTextFill(props['fill'], ctxt.theme.textColor),
      fontFamilyFallback: fontFamily,
      fontSize: fontSize * (resize ?? 1),
      height: props['line-height'],
      fontStyle: props['font-style'],
      fontWeight: props['font-weight'],
      fontFeatures: props['font-variant'],
      decoration: props['text-decoration'] == 'underline'
          ? TextDecoration.underline
          : null,
    );
  }

  String toGabcString() {
    final buf = StringBuffer();
    for (var t in activeTags) {
      buf.write('<$t>');
    }
    buf.write(text);
    for (var t in activeTags) {
      buf.write('</$t>');
    }
    return buf.toString();
  }
}

/// Helper for parsing nested styling markup.
class MarkupStackFrame {
  MarkupStackFrame(
    this.tagName,
    this.startIndex,
    this.propertyArray, [
    this.symbol = '',
    this.openingText,
  ]);

  final String tagName;
  final int startIndex;
  final List<Map<String, dynamic>> propertyArray;
  final String symbol;
  final String? openingText;

  Map<String, dynamic> get properties {
    final result = <String, dynamic>{};
    for (final props in propertyArray) {
      result.addAll(props);
    }
    return result;
  }

  static MarkupStackFrame createStackFrame(
    ChantContext ctxt,
    String tagName,
    int startIndex, [
    Map<String, dynamic> extraProperties = const {},
    String symbol = '',
    String? openingText,
  ]) {
    return MarkupStackFrame(
      tagName,
      startIndex,
      [ctxt.fontStyleDictionary[tagName] ?? {}, extraProperties],
      symbol,
      openingText,
    );
  }
}

const Map<String, String> _subsForTspans = {
  '&': '&amp;',
  '<': '&lt;',
  '>': '&gt;',
};

String escapeForTspan(String string) {
  return string.replaceAllMapped(
    RegExp(r'[&<>]'),
    (match) => _subsForTspans[match[0]] ?? match[0]!,
  );
}

/// Converts a map of text style [properties] into a list in CSS syntax.
String getCssForProperties(Map<String, dynamic> properties) {
  return properties.entries
      .where((entry) => entry.key != 'class' && entry.value != null)
      .map((e) => '${e.key}: ${cssString(e.value)};')
      .join();
}

/// Converts a [value] to it CSS representation.
String cssString(dynamic value) => switch (value) {
  Color c => c.toSvgString(),
  FontWeight w => w.toSvgString() ?? 'normal',
  FontStyle s => s.toSvgString() ?? 'normal',
  List<FontFeature> fs => fs.map((f) => f.toSvgString()).join(' '),
  _ => value.toString(),
};
