import 'dart:typed_data';
import 'dart:ui';

import 'ast.dart';
import 'chant_context.dart';
import 'core.dart';
import 'drawing.dart';
import 'elements/brace_point.dart';
import 'elements/horizontal_episema.dart';
import 'elements/mora.dart';
import 'elements/notation/accidental.dart';
import 'elements/notation/area_boundary.dart';
import 'elements/notation/chant_line_break.dart';
import 'elements/notation/chant_notation_element.dart';
import 'elements/notation/clefs.dart';
import 'elements/notation/custos.dart';
import 'elements/notation/dividers.dart';
import 'elements/notation/neumes.dart';
import 'elements/notation/text_only.dart';
import 'elements/text.dart';
import 'elements/text/lyric_protrusion.dart';
import 'elements/visualizers.dart';
import 'glyphs.dart';
import 'trailing_space.dart';

// reusable reg exps
final RegExp _syllablesRegex = RegExp(
  r'(?=\S)((?:<v>[\s\S]*?<\/v>|[^(])*)(?:\(?([^)]*)\)?)?',
);
final RegExp _altTranslationRegex = RegExp(
  r'<alt>(.*?)<\/alt>|\[(alt:)?(.*?)\]',
);
final RegExp _lyricAreaTagRegex = RegExp(r'<(\/)?(eu|nlba)>');
final RegExp _lyricClearRegex = RegExp(r'<\s*clear\s*\/?\s*>');
final RegExp _lyricProtrusionRegex = RegExp(
  r'<\s*pr\s*(?::\s*(\d*\.?\d+|\d+\.)\s*)?\/?\s*>',
);
final RegExp _lyricControlRegex = RegExp(
  r'<\s*clear\s*\/?\s*>|<\s*pr\s*(?::\s*(\d*\.?\d+|\d+\.)\s*)?\/?\s*>',
);

class _SyllableAreas {
  AreaBoundary? euouae;
  AreaBoundary? noLineBreak;
}

void _setAreaBoundaries(
  List<ChantNotationElement> items,
  _SyllableAreas areas,
) {
  if (items.isEmpty) return;

  void setStart(
    AreaBoundary? area,
    AreaBoundary? existing,
    void Function(AreaBoundary) set,
  ) {
    if (area?.start == true) {
      set(AreaBoundary(start: true, end: existing?.end ?? area?.end));
    }
  }

  void setEnd(
    AreaBoundary? area,
    AreaBoundary? existing,
    void Function(AreaBoundary) set,
  ) {
    if (area?.end == true) {
      set(AreaBoundary(start: existing?.start ?? area?.start, end: true));
    }
  }

  setStart(
    areas.euouae,
    items.first.euouae,
    (area) => items.first.euouae = area,
  );
  setEnd(areas.euouae, items.last.euouae, (area) => items.last.euouae = area);
  setStart(
    areas.noLineBreak,
    items.first.noLineBreak,
    (area) => items.first.noLineBreak = area,
  );
  setEnd(
    areas.noLineBreak,
    items.last.noLineBreak,
    (area) => items.last.noLineBreak = area,
  );
}

String _readSyllableControls(String text, _SyllableAreas areas) {
  final printedText = text
      .replaceAllMapped(_lyricAreaTagRegex, (match) {
        final closing = match[1] != null;
        final name = match[2] == 'eu' ? 'euouae' : 'noLineBreak';
        final current = name == 'euouae' ? areas.euouae : areas.noLineBreak;
        final boundary = AreaBoundary(
          start: closing ? current?.start : true,
          end: closing ? true : current?.end,
        );
        if (name == 'euouae') {
          areas.euouae = boundary;
        } else {
          areas.noLineBreak = boundary;
        }
        return '';
      })
      .replaceAll(_lyricClearRegex, '')
      .replaceAll(_lyricProtrusionRegex, '');
  return printedText != text && printedText.trim().isEmpty ? '' : printedText;
}

int _leadingLyricMarkupLength(String text) {
  var offset = 0;
  var sourceLength = 0;
  while (offset < text.length) {
    final areaTag = _lyricAreaTagRegex.matchAsPrefix(text, offset);
    if (areaTag != null) {
      sourceLength += areaTag[0]!.length;
      offset = areaTag.end;
      continue;
    }
    final lyricControl = _lyricControlRegex.matchAsPrefix(text, offset);
    if (lyricControl != null) {
      offset = lyricControl.end;
      continue;
    }
    final match = _altTranslationRegex.matchAsPrefix(text, offset);
    if (match == null) break;
    sourceLength += match[0]!.length;
    offset = match.end;
  }
  return sourceLength;
}

int _lyricTextIndex(ChantContext ctxt, Lyric lyric, int index) {
  final prefix = ctxt.textStyles['lyric']?['prefix'];
  if (prefix is String) index += prefix.length;
  var textIndex = 0;
  for (final span in lyric.spans) {
    if (index < span.index + span.text.length) {
      return textIndex + (index > span.index ? index - span.index : 0);
    }
    textIndex += span.text.length;
  }
  return textIndex;
}

final RegExp _notationsRegex = RegExp(
  r'z0|z|Z|(::|(?::|[,;][1-8]?|`)_?)|(?:[cfg]|cb|treble-?|xp-?)[1-5]|(?:\/+(?:0|(?:\[-?[0-9]+(?:\.?[0-9]*)\]))?)| |\!|-?@?[a-nA-N][oOwWvVrRsxyXY#~\+><_\.'
  r"'0123459|]*(?:\[[^\]]*\]?)*|\{([^}]+)\}?",
);
const int _notationsRegexGroupBar = 1;
const int _notationsRegexGroupInsideBraces = 2;

final RegExp _bracketedCommandRegex = RegExp(r'^([a-z]+):(.*)');

// for the brace string inside of [ and ] in notation data
// the capturing groups are:
//  1. o or u, to indicate over or under
//  2. b, cb, or cba, to indicate the brace type
//  3. 0 or 1 to indicate the attachment point
//  4. { or } to indicate opening/closing (this group will be null if the metric version is used)
//  5. a float indicating the millimeter length of the brace (not supported yet)
final RegExp _braceSpecRegex = RegExp(
  r'([ou])(b|cb|cba):([01])(?:([{}])|;(\d*(?:\.\d+)?)mm)',
);
final RegExp _trailingSpaceSpec = RegExp(
  r'(?<cuts>\/+)(?:(?<half>0)|(?:\[(?<factor>-?[0-9]+(?:\.?[0-9]*))\]))?',
);
final RegExp regexHeaderEnd = RegExp(r'(?:^|\n)%%+[ \t\r]*(?:\n|$)');
final RegExp regexHeaderEndLine = RegExp(r'^%%+[ \t\r]*$');
final RegExp regexHeaderLine = RegExp(
  r'^([\w\-_.]+):\s*(.*?)(;;?[ \t]*)?$',
  caseSensitive: false,
);
final RegExp regexHeaderValueEnd = RegExp(r'^(.*?);;?[ \t]*$');
final RegExp regexHeaderNotValue = RegExp(r'^(?:[\w\-_.]+:|[%#])');
final RegExp regexHeaderComment = RegExp(r'^%.*');

({List<String> values, int end})? _multiLineHeaderValue(
  List<String> lines,
  int start,
) {
  final values = <String>[];
  for (var i = start + 1; i < lines.length; ++i) {
    if (regexHeaderNotValue.hasMatch(lines[i])) break;
    final match = regexHeaderValueEnd.firstMatch(lines[i]);
    if (match != null) {
      return (values: [...values, match.group(1)!], end: i);
    }
    values.add(lines[i]);
  }
  return null;
}

List<String> _headerLines(String key, String value) =>
    value.contains('\n') ? '$key: $value;;'.split('\n') : ['$key: $value;'];

int _elementCountForNotations(List<ChantNotationElement> items) {
  return items.fold(0, (sum, item) {
    final d = item;
    return sum + ((d is Neume) ? d.notes.length : 1);
  });
}

/// Represents and parses the header of a gabc source string.
class GabcHeader {
  /// Returns the length of the header in [gabc] string including delimiter.
  static int getLength(String gabc) {
    final match = regexHeaderEnd.firstMatch(gabc);
    return match != null ? match.end : 0;
  }

  GabcHeader.empty() {
    original = '';
  }

  /// Parses header values in a GABC [text].
  GabcHeader.fromSource(String text) {
    original = '';
    final match = regexHeaderEnd.firstMatch(text);
    if (match != null) {
      final txtHeader = text.substring(0, match.end);
      original = txtHeader;
      final lines = txtHeader.split(RegExp(r'\r?\n'));
      for (var i = 0; i < lines.length; ++i) {
        final line = lines[i];
        var lineMatch = regexHeaderLine.firstMatch(line);
        if (lineMatch != null) {
          final key = lineMatch.group(1)!;
          final camelKey = key.replaceAllMapped(
            RegExp(r'-([a-z])'),
            (m) => m.group(1)!.toUpperCase(),
          );
          var value = lineMatch.group(2)!;
          final multiLine = lineMatch.group(3) == null
              ? _multiLineHeaderValue(lines, i)
              : null;
          if (multiLine != null) {
            value = [value, ...multiLine.values].join('\n');
            i = multiLine.end;
          }
          if (this[key] != null) {
            final arrayName = '${key}Array';
            if (this[arrayName] == null) {
              this[arrayName] = [this[key]];
            }
            (this[arrayName] as List).add(value);
          } else {
            this[key] = value;
          }
          if (camelKey != key) this[camelKey] = this[key];
        } else if ((lineMatch = regexHeaderComment.firstMatch(line)) != null) {
          if (!regexHeaderEndLine.hasMatch(line)) {
            lineMatch = regexHeaderLine.firstMatch(line.substring(1));
            if (lineMatch != null) {
              final key = lineMatch.group(1)!;
              final camelKey = key.replaceAllMapped(
                RegExp(r'-([a-z])'),
                (m) => m.group(1)!.toUpperCase(),
              );
              cValues[key] = lineMatch.group(2)!;
              if (camelKey != key) cValues[camelKey] = cValues[key]!;
            } else {
              comments[i] = line;
            }
          }
        }
      }
    }
  }

  final Map<int, String> comments = {};
  final Map<String, String> cValues = {};
  late String original;

  final Map<String, dynamic> _values = {};

  dynamic operator [](String key) => _values[key];
  void operator []=(String key, dynamic value) {
    _values[key] = value;
  }

  int readInt(String key, int fallback) =>
      int.tryParse(this[key] ?? '') ?? fallback;

  /// Parses scalar entry: either a number (interpreted in [defaultUnit])
  /// or a string like `"124.3mm"`.
  /// Returns [fallback] when entry at [key] is null or cannot be parsed.
  Scalar readScalar(String key, Scalar fallback) => switch (this[key]) {
    null => fallback,
    num n => Scalar(n.toDouble(), Unit.deviceIndependent),
    String s => Scalar.tryParse(s) ?? fallback,
    _ => fallback,
  };

  /// Parses color entry: either #rgb, #rrggbb, #rrggbbaa or red and black.
  /// Returns [fallback] when entry at [key] is null or cannot be parsed.
  Color readColor(String key, Color fallback) =>
      parseColor(this[key]) ?? fallback;

  /// Parses number entry.
  /// Returns [fallback] when entry at [key] is null or cannot be parsed.
  double readDouble(String key, double fallback) =>
      double.tryParse(this[key] ?? '') ?? fallback;

  bool containsKey(String key) => _values.containsKey(key);

  /// Removes [key] and its variants: the `<key>Array` entry and both
  /// kebab-case/camelCase spellings of the key and its array.
  ///
  /// The header stores entries under multiple conventions, so removal always
  /// clears all of them.
  void remove(String key) {
    final alternateKey = key.contains('-')
        ? key.replaceAllMapped(
            RegExp(r'-([a-z])'),
            (m) => m.group(1)!.toUpperCase(),
          )
        : key.replaceAllMapped(
            RegExp(r'[A-Z]'),
            (m) => '-${m.group(0)!.toLowerCase()}',
          );
    for (final variant in {key, alternateKey}) {
      _values.remove(variant);
      _values.remove('${variant}Array');
    }
  }

  /// Removes all entries where the key matches [keys] pattern.
  ///
  /// The header stores entries under multiple conventions, so removal always
  /// clears all of them: camelCase, kebab-case and `<key>Array`.
  void removeAll(Pattern keys) {
    _values.entries
        .where((e) => keys.matchAsPrefix(e.key) != null)
        .toList()
        .forEach((e) => remove(e.key));
  }

  /// Sets [key] to [value] if it differs from [kDefaultValue];
  /// removes [key] otherwise.
  void put(String key, String value, String kDefaultValue) {
    remove(key);
    if (value != kDefaultValue) {
      this[key] = value;
    }
  }

  /// Sets a header entry, treating it as an array entry (`<key>Array`)
  /// when [index] is given: the array is created from the scalar entry if
  /// needed, and the element at [index] is replaced.
  ///
  /// An empty [value] removes the entry instead: the scalar entry, or the
  /// array element at [index] (an array that becomes empty removes both the
  /// array and the scalar entry).
  void setEntry(String key, String value, [int? index]) {
    if (index == null) {
      remove(key);
      if (value.isNotEmpty) {
        this[key] = value;
      }
      return;
    }
    final arrayKey = '${key}Array';
    if (value.isEmpty) {
      final existing = this[arrayKey] as List?;
      if (existing == null) {
        remove(key);
        return;
      }
      final list = [...existing]..removeAt(index);
      if (list.isEmpty) {
        remove(key);
      } else {
        remove(key);
        this[arrayKey] = list;
      }
      return;
    }
    final existing = this[arrayKey] as List?;
    final list = existing != null ? [...existing] : <String>[];
    remove(key);
    while (list.length <= index) {
      list.add('');
    }
    list[index] = value;
    this[arrayKey] = list;
    this[key] = list.firstWhere(
      (entry) => entry.isNotEmpty,
      orElse: () => value,
    );
  }

  Iterable<String> get keys => _values.keys;

  @override
  String toString() {
    final result = <String>[];
    final processedKeys = <String>{};
    for (final key in _values.keys) {
      if (processedKeys.contains(key)) continue;
      if (_values[key] is! String ||
          RegExp(r'^(length|original|comments|cValues)$').hasMatch(key)) {
        continue;
      }
      final alternateKey = key.contains('-')
          ? key.replaceAllMapped(
              RegExp(r'-([a-z])'),
              (m) => m.group(1)!.toUpperCase(),
            )
          : key.replaceAllMapped(
              RegExp(r'[A-Z]'),
              (m) => '-${m.group(0)!.toLowerCase()}',
            );
      if (alternateKey != key && _values.containsKey(alternateKey)) {
        processedKeys.add(key);
        processedKeys.add(alternateKey);
        // Output using the original key form from parse
        final array = _values['${key}Array'];
        if (array != null) {
          for (var i = 0; i < (array as List).length; ++i) {
            result.addAll(_headerLines(key, array[i] as String));
          }
        } else {
          result.addAll(_headerLines(key, _values[key] as String));
        }
      } else {
        processedKeys.add(key);
        final array = _values['${key}Array'];
        if (array != null) {
          for (var i = 0; i < (array as List).length; ++i) {
            result.addAll(_headerLines(key, array[i] as String));
          }
        } else {
          result.addAll(_headerLines(key, _values[key] as String));
        }
      }
    }
    for (final key in cValues.keys) {
      if (key.isEmpty || !cValues.containsKey(key)) continue;
      result.add('%$key: ${cValues[key]};');
    }
    for (final i in comments.keys) {
      if (!comments.containsKey(i)) continue;
      try {
        result.insert(i, comments[i]!);
      } catch (e) {
        // ignore
      }
    }
    return '${result.join('\n')}\n%%\n';
  }

  Map<String, dynamic> toMap() => Map.from(_values);
}

enum DiffType { equal, insert, delete }

class Diff {
  final DiffType code;
  final List<dynamic> values;

  Diff(this.code, this.values);
}

/// The main gabc parser. Takes gabc source code and produces [Word]s
/// describing the chant.
class Gabc {
  /// State for automatic brace ending tracking.
  static BracePoint? needToEndBrace;

  /// Takes gabc source code (without the header info) and returns an array
  /// of [Word]s describing the chant.
  static List<Word> fromSource(ChantContext ctxt, String gabcSource) {
    final headerLength = GabcHeader.getLength(gabcSource);
    final source = gabcSource.substring(headerLength);
    final words = splitWords(source);

    // set the default clef
    ctxt.activeClef = Clef.defaultClef();
    ctxt.activeClef!.resetAccidentals();
    needToEndBrace = null;

    final mappings = createAstFromWords(ctxt, words, headerLength);

    // always set the last notation to have a trailingSpace of 0
    if (mappings.isNotEmpty && mappings.last.notations.isNotEmpty) {
      mappings.last.notations.last.trailingSpace = TrailingSpace.zero;
    }

    return mappings;
  }

  /// A simple general purpose diff algorithm adapted here for comparing
  /// an array of existing mappings with an updated list of gabc words.
  ///
  /// [before] is an array of mappings, and [after] is an array of strings
  /// (gabc words).
  ///
  /// Returns a list of Diff objects, with the code being a DiffType
  /// (.delete, .insert, .equal) and the values being a list of values from
  /// the original before and/or after lists.
  ///
  /// Based on https://github.com/paulgb/simplediff/
  static List<Diff> diffDescriptorsAndNewWords(
    List<Word> before,
    List<String> after,
  ) {
    var prefixLength = 0;
    var suffixLength = 0;
    while (prefixLength < before.length &&
        prefixLength < after.length &&
        before[prefixLength].source == after[prefixLength]) {
      prefixLength++;
    }
    while (suffixLength < before.length - prefixLength &&
        suffixLength < after.length - prefixLength &&
        before[before.length - 1 - suffixLength].source ==
            after[after.length - 1 - suffixLength]) {
      suffixLength++;
    }

    final result = <Diff>[];
    if (prefixLength > 0) {
      result.add(Diff(.equal, after.sublist(0, prefixLength)));
    }
    result.addAll(
      _diffByLongestCommonSubstring(
        before.sublist(prefixLength, before.length - suffixLength),
        after.sublist(prefixLength, after.length - suffixLength),
      ),
    );
    if (suffixLength > 0) {
      result.add(Diff(.equal, after.sublist(after.length - suffixLength)));
    }
    return result;
  }

  /// Diffs middle sections after [diffDescriptorsAndNewWords] strips common
  /// prefixes and suffixes.
  static List<Diff> _diffByLongestCommonSubstring(
    List<Word> before,
    List<String> after,
  ) {
    final oldIndexMap = <String, List<int>>{};
    for (var i = 0; i < before.length; i++) {
      oldIndexMap.putIfAbsent(before[i].source, () => []);
      oldIndexMap[before[i].source]!.add(i);
    }

    var overlap = Int32List(before.length);
    var nextOverlap = Int32List(before.length);
    List<int>? overlapIndices;
    var startOld = 0, startNew = 0, subLength = 0;

    for (var inew = 0; inew < after.length; inew++) {
      final indices = oldIndexMap[after[inew]];
      if (indices != null) {
        for (final iold in indices) {
          nextOverlap[iold] = (iold > 0 ? overlap[iold - 1] : 0) + 1;
          if (nextOverlap[iold] > subLength) {
            subLength = nextOverlap[iold];
            startOld = iold - subLength + 1;
            startNew = inew - subLength + 1;
          }
        }
      }
      if (overlapIndices != null) {
        for (final iold in overlapIndices) {
          overlap[iold] = 0;
        }
      }
      final previousOverlap = overlap;
      overlap = nextOverlap;
      nextOverlap = previousOverlap;
      overlapIndices = indices;
    }

    if (subLength == 0) {
      final result = <Diff>[];
      if (before.isNotEmpty) result.add(Diff(.delete, before));
      if (after.isNotEmpty) result.add(Diff(.insert, after));
      return result;
    }

    return [
      ..._diffByLongestCommonSubstring(
        before.sublist(0, startOld),
        after.sublist(0, startNew),
      ),
      Diff(.equal, after.sublist(startNew, startNew + subLength)),
      ..._diffByLongestCommonSubstring(
        before.sublist(startOld + subLength),
        after.sublist(startNew + subLength),
      ),
    ];
  }

  /// Takes an array of gabc words and returns an array of [Word]
  /// objects, one for each word.
  static List<Word> createAstFromWords(
    ChantContext ctxt,
    List<String> words, [
    int sourceIndex = 0,
  ]) {
    final mappings = <Word>[];
    var wordLength = 0;
    final lastTranslationNeumes = <dynamic>[];

    for (var i = 0; i < words.length; i++) {
      sourceIndex += wordLength;
      wordLength = words[i].length;
      final word = words[i];

      if (word.trim().isEmpty) continue;

      final mapping = createWordFromSource(
        ctxt,
        word,
        sourceIndex,
        lastTranslationNeumes,
      );

      mappings.add(mapping);
    }

    return mappings;
  }

  /// Performs and applies a rudimentary diff between a previously parsed set
  /// of mappings and a new gabc source text. The mappings array passed in is
  /// changed in place to be updated from the new source.
  static int updateAstFromSource(
    ChantContext ctxt,
    List<Word> mappings,
    String newGabcSource, {
    int? insertionIndex,
    int? oldInsertionIndex,
  }) {
    final headerLength = GabcHeader.getLength(newGabcSource);
    final source = newGabcSource.substring(headerLength);
    final newWords = splitWords(source);
    // Reparse the former last word if it may no longer have final spacing.
    var wordsUnchanged = mappings.length == newWords.length;
    for (var i = 0; wordsUnchanged && i < mappings.length; i++) {
      wordsUnchanged = mappings[i].source == newWords[i];
    }
    if (mappings.isNotEmpty && !wordsUnchanged) {
      mappings.removeLast();
    }

    // A note's 0/9 modifier only affects it under a Chi-Rho clef. Remember
    // the clef kind each retained word was parsed under so changed context
    // can trigger a fresh parse.
    final parsedUnderChiRho = Map<Word, bool>.identity();
    var underChiRho = false;
    for (final oldMapping in mappings) {
      parsedUnderChiRho[oldMapping] = underChiRho;
      for (final notation in oldMapping.notations) {
        if (notation is Clef) underChiRho = notation is ChiRhoClef;
      }
    }

    final insIdx = insertionIndex ?? -1;
    final oldInsIdx = oldInsertionIndex ?? -1;

    final results = diffDescriptorsAndNewWords(mappings, newWords);

    int index = 0;
    int sourceIndex = headerLength;
    int wordLength = 0;
    int elementIndex = 0;
    Word mapping;

    ctxt.activeClef = Clef.defaultClef();
    ctxt.activeClef!.resetAccidentals();
    needToEndBrace = null;

    var lastTranslationNeumes = <dynamic>[];
    for (var i = 0; i < results.length; i++) {
      final resultCode = results[i].code;
      final resultValues = results[i].values;

      if (index > 0) {
        sourceIndex =
            mappings[index - 1].sourceIndex +
            (mappings[index - 1].source).length;
      }
      if (resultCode == DiffType.equal) {
        final sourceIndexDiff = sourceIndex - mappings[index].sourceIndex;
        for (var j = 0; j < resultValues.length; j++, index++) {
          mapping = mappings[index];
          if (elementIndex == 0 &&
              mapping.notations.isNotEmpty &&
              mapping.notations[0] is Clef) {
            elementIndex = -1;
          }
          if (insIdx >= elementIndex || oldInsIdx >= elementIndex) {
            final elementCount = _elementCountForNotations(mapping.notations);
            if ((insIdx >= elementIndex &&
                    insIdx < elementIndex + elementCount) ||
                (oldInsIdx >= elementIndex &&
                    oldInsIdx < elementIndex + elementCount)) {
              final si = mapping.sourceIndex + sourceIndexDiff;
              mapping = createWordFromSource(
                ctxt,
                resultValues[j] as String,
                si,
                lastTranslationNeumes,
                insIdx - elementIndex,
              );
              mappings[index] = mapping;
              elementIndex += elementCount;
              continue;
            }
            elementIndex += elementCount;
          }
          if (parsedUnderChiRho[mapping] != (ctxt.activeClef is ChiRhoClef)) {
            final si = mapping.sourceIndex + sourceIndexDiff;
            mapping = createWordFromSource(
              ctxt,
              resultValues[j] as String,
              si,
              lastTranslationNeumes,
            );
            mappings[index] = mapping;
            continue;
          }
          mapping.sourceIndex += sourceIndexDiff;
          for (final syllable in mapping.syllables) {
            syllable.sourceIndex += sourceIndexDiff;
          }
          for (var k = 0; k < mapping.notations.length; k++) {
            final curNotation = mapping.notations[k];
            if (curNotation is Custos) {
              curNotation.resetDependencies();
            } else if (curNotation is Neume) {
              curNotation.resetDependencies();
            }

            if (curNotation.resetsAccidentalsBefore) {
              ctxt.activeClef!.resetAccidentals();
            }
            if (curNotation is Clef) {
              ctxt.activeClef = curNotation;
              curNotation.resetAccidentals();
            }

            if (curNotation is Accidental) {
              curNotation.pitch = ctxt.activeClef!.staffPositionToPitch(
                curNotation.staffPosition,
              );
              ctxt.activeClef?.activeAccidental = curNotation;
            } else if (curNotation is Divider &&
                curNotation.resetsAccidentals) {
              ctxt.activeClef?.resetAccidentals();
            }

            if (curNotation case Neume(:final notes)) {
              for (var l = 0; l < notes.length; ++l) {
                final note = notes[l];
                note.sourceIndex = (note.sourceIndex ?? 0) + sourceIndexDiff;
                if (sourceIndexDiff != 0) {
                  if (note.choralSign case final choralSign?) {
                    choralSign.sourceIndex += sourceIndexDiff;
                  }
                  if (note.alText case final alText?) {
                    // Note-attached text is also present in the notation's
                    // alText list, which is shifted below.
                    if (!curNotation.alText.contains(alText)) {
                      alText.sourceIndex += sourceIndexDiff;
                    }
                  }
                  for (final mora in note.morae) {
                    if (mora.sourceIndex case final moraIndex?) {
                      mora.sourceIndex = moraIndex + sourceIndexDiff;
                    }
                  }
                  for (final episema in note.episemata) {
                    if (episema.sourceIndex case final episemaIndex?) {
                      episema.sourceIndex = episemaIndex + sourceIndexDiff;
                    }
                  }
                }
                note.pitch = _pitchForNote(ctxt.activeClef!, note);
                if (note.braceEnd != null &&
                    (note.braceEnd as BracePoint).automatic) {
                  note.braceEnd = null;
                }
                if (needToEndBrace != null &&
                    note.braceStart == null &&
                    note.braceEnd == null) {
                  note.braceEnd = BracePoint(
                    note,
                    needToEndBrace!.isAbove,
                    needToEndBrace!.shape,
                    needToEndBrace!.attachment == BraceAttachment.left
                        ? BraceAttachment.right
                        : BraceAttachment.left,
                  );
                  (note.braceEnd as BracePoint).automatic = true;
                  needToEndBrace = null;
                } else if (note.braceStart != null &&
                    (note.braceStart as BracePoint).automatic) {
                  needToEndBrace = note.braceStart;
                }
              }
            }
            if (curNotation.translationText.isNotEmpty) {
              for (var l = 0; l < curNotation.translationText.length; ++l) {
                final transText = curNotation.translationText[l];
                transText.endNeume = null;
                transText.sourceIndex += sourceIndexDiff;
                if (transText.textAnchor == .end &&
                    lastTranslationNeumes.isNotEmpty) {
                  final lastTranslationText =
                      lastTranslationNeumes[0].translationText[l];
                  if (lastTranslationText != null) {
                    lastTranslationText.endNeume = curNotation;
                  }
                }
              }
              if (lastTranslationNeumes.isEmpty) {
                lastTranslationNeumes.add(curNotation);
              } else {
                lastTranslationNeumes[0] = curNotation;
              }
            }
            if (sourceIndexDiff != 0) {
              if (curNotation.sourceIndex is int) {
                curNotation.sourceIndex =
                    curNotation.sourceIndex! + sourceIndexDiff;
              }
              for (var l = 0; l < curNotation.lyrics.length; ++l) {
                curNotation.lyrics[l].sourceIndex += sourceIndexDiff;
              }
              if (curNotation.alText.isNotEmpty) {
                for (var l = 0; l < curNotation.alText.length; ++l) {
                  curNotation.alText[l].sourceIndex += sourceIndexDiff;
                }
              }
            }
          }
        }
      } else if (resultCode == DiffType.delete) {
        mappings.removeRange(index, index + resultValues.length);
      } else if (resultCode == DiffType.insert) {
        for (var j = 0; j < resultValues.length; j++) {
          wordLength = (resultValues[j] as String).length;
          if ((resultValues[j] as String).trim().isEmpty) {
            sourceIndex += wordLength;
            continue;
          }
          mapping = createWordFromSource(
            ctxt,
            resultValues[j] as String,
            sourceIndex,
            lastTranslationNeumes,
            insIdx - elementIndex,
          );

          if (elementIndex == 0 &&
              mapping.notations.isNotEmpty &&
              mapping.notations[0] is Clef) {
            elementIndex = -1;
            final elementCount = _elementCountForNotations(mapping.notations);
            if (insIdx >= 0 && insIdx < elementCount) {
              mapping = createWordFromSource(
                ctxt,
                resultValues[j] as String,
                sourceIndex,
                lastTranslationNeumes,
                insIdx - elementIndex,
              );
            }
          }

          for (var k = 0; k < mapping.notations.length; k++) {
            final curNotation = mapping.notations[k];
            elementIndex += curNotation is Neume ? curNotation.notes.length : 1;
            if (curNotation is Clef) {
              ctxt.activeClef = curNotation;
            }
          }

          mappings.insert(index++, mapping);
          sourceIndex += wordLength;
        }
      }
    }

    // always set the last notation to have a trailingSpace of 0
    if (mappings.isNotEmpty && mappings.last.notations.isNotEmpty) {
      mappings.last.notations.last.trailingSpace = TrailingSpace.zero;
    }

    return headerLength;
  }

  /// Takes a gabc word and returns a [Word] object that contains the
  /// gabc word source text as well as the generated notations.
  static Word createWordFromSource(
    ChantContext ctxt,
    String source,
    int sourceIndex,
    List<dynamic> lastTranslationNeumes, [
    int? insertionIndex,
  ]) {
    final syllables = parseWord(source, sourceIndex);
    var trailingAreas = _SyllableAreas();
    if (syllables.isNotEmpty) {
      final lastSyllable = syllables.last;
      final trailingControls = _SyllableAreas();
      if (lastSyllable.rawNotations.isEmpty &&
          lastSyllable.rawLyrics.isNotEmpty &&
          _readSyllableControls(
            lastSyllable.rawLyrics,
            trailingControls,
          ).isEmpty) {
        syllables.removeLast();
        trailingAreas = trailingControls;
      }
    }
    final notations = <ChantNotationElement>[];
    var currSyllable = 0;
    var resetAccidentals = false;

    for (var j = 0; j < syllables.length; j++) {
      final syllable = syllables[j];

      var lyricText = syllable.rawLyrics.replaceAllMapped(
        RegExp(r'(^|<\/sp>)([\s\S]*?)($|<sp>)'),
        (m) => '${m[1]}${m[2]!.replaceAll('~', ' ')}${m[3]}',
      );
      var alText = <AboveLinesText>[];
      var translationText = <TranslationText>[];
      final notationData = syllable.rawNotations;
      final areas = _SyllableAreas();
      final printedText = _readSyllableControls(lyricText, areas);
      final isControlOnlySyllable = lyricText.isNotEmpty && printedText.isEmpty;
      if (printedText.isEmpty) lyricText = '';

      if (notationData.isEmpty && isControlOnlySyllable) continue;

      // new words reset the accidentals, per the Solesmes style (see LU xviij)
      if (currSyllable == 0 &&
          RegExp(r'[a-z]', caseSensitive: false).hasMatch(printedText) &&
          RegExp(r'[a-n]', caseSensitive: false).hasMatch(notationData)) {
        (ctxt.activeClef as Clef).resetAccidentals();
        resetAccidentals = true;
      }

      final items = parseNotations(
        ctxt,
        notationData,
        syllable.sourceIndex + syllable.rawLyrics.length + 1,
        insertionIndex,
      );

      if (items.isEmpty) continue;
      _setAreaBoundaries(items, areas);

      if (resetAccidentals) {
        items[0].resetsAccidentalsBefore = true;
        resetAccidentals = false;
      }

      if (insertionIndex != null && insertionIndex >= 0) {
        insertionIndex -= _elementCountForNotations(items);
      }

      items[0].firstOfSyllable = printedText.isNotEmpty;
      items[0].firstOfParentheses = true;
      for (final i in items) {
        i.syllable = syllable;
      }
      syllable.notations.addAll(items);
      notations.addAll(items);

      // add the lyrics and/or alText to the first notation that makes sense...
      ChantNotationElement? notationWithLyrics;
      for (var i = 0; i < items.length; i++) {
        final cne = items[i];

        if (cne is Accidental && i + 1 < items.length) continue;

        notationWithLyrics = cne;
        break;
      }

      // process alt/translation text from lyricText
      var indexOffset = 0;
      // Pipe-separated lyric segments and their source offsets relative to
      // the syllable start. Markers stripped from lyricText below occupy
      // source space, so each lyric's source index must be derived from
      // rawLyrics rather than from the stripped text.
      final rawSegments = syllable.rawLyrics.split('|');
      final segmentOffsets = <int>[];
      var segmentScan = 0;
      for (final segment in rawSegments) {
        segmentOffsets.add(segmentScan);
        segmentScan += segment.length + 1;
      }
      RegExpMatch? vMatch;
      while ((vMatch = _altTranslationRegex.firstMatch(lyricText)) != null) {
        final m = vMatch!;
        final index = m.start;
        lyricText =
            lyricText.substring(0, index) +
            lyricText.substring(index + m[0]!.length);
        final adjustedIndex = index + syllable.sourceIndex + indexOffset + 1;
        if (m[1] != null) {
          final elem = AboveLinesText(
            ctxt,
            m[1]!,
            notationWithLyrics!,
            adjustedIndex + 4,
          );
          alText.add(elem);
        } else if (m[2] != null) {
          final elem = AboveLinesText(
            ctxt,
            m[3]!,
            notationWithLyrics!,
            adjustedIndex + m[2]!.length,
          );
          alText.add(elem);
        } else {
          final elem = TranslationText(
            ctxt,
            m[3]!,
            notationWithLyrics!,
            adjustedIndex,
          );
          translationText.add(elem);
        }
        indexOffset += m[0]!.length;
      }
      lyricText = lyricText.replaceAll(_lyricAreaTagRegex, '');
      if (lyricText.isEmpty && alText.isEmpty) continue;

      if (notationWithLyrics == null) break;

      if (alText.isNotEmpty) {
        notationWithLyrics.alText = alText;
      }

      if (translationText.isNotEmpty) {
        notationWithLyrics.translationText = translationText;
        for (var i = 0; i < translationText.length; ++i) {
          final transText = translationText[i];
          if (transText.textAnchor == .end &&
              lastTranslationNeumes.isNotEmpty) {
            final lastTranslationText =
                lastTranslationNeumes[0].translationText[i];
            if (lastTranslationText != null) {
              lastTranslationText.endNeume = notationWithLyrics;
            }
          }
        }
        if (lastTranslationNeumes.isEmpty) {
          lastTranslationNeumes.add(notationWithLyrics);
        } else {
          lastTranslationNeumes[0] = notationWithLyrics;
        }
      }

      if (lyricText.isEmpty) continue;

      LyricType proposedLyricType;

      final cne = items.last;
      if (cne is! Neume && cne is! TextOnly) {
        proposedLyricType = LyricType.directive;
      } else if (currSyllable == 0 && j == syllables.length - 1) {
        proposedLyricType = LyricType.singleSyllable;
      } else if (currSyllable == 0 && j < syllables.length - 1) {
        proposedLyricType = LyricType.beginningSyllable;
      } else if (j == syllables.length - 1) {
        proposedLyricType = LyricType.endingSyllable;
      } else {
        proposedLyricType = LyricType.middleSyllable;
      }

      currSyllable++;

      final lyricSourceIndices = <int>[
        for (var s = 0; s < rawSegments.length; s++)
          syllable.sourceIndex +
              segmentOffsets[s] +
              _leadingLyricMarkupLength(rawSegments[s]),
      ];

      final lyrics = createSyllableLyrics(
        ctxt,
        lyricText,
        proposedLyricType,
        notationWithLyrics,
        items,
        lyricSourceIndices,
      );

      if (lyrics == null || lyrics.isEmpty) continue;

      notationWithLyrics.lyrics = lyrics;
    }

    _setAreaBoundaries(notations, trailingAreas);
    final word = Word(source, syllables, notations, sourceIndex);
    for (final n in notations) {
      n.word = word;
    }
    return word;
  }

  /// Returns an array of lyrics (an array because each syllable can have
  /// multiple lyrics).
  ///
  /// [sourceIndices] holds the source index of each pipe-separated lyric
  /// segment; markers stripped from [text] occupy source space, so indices
  /// cannot be recovered from [text] alone.
  static List<Lyric>? createSyllableLyrics(
    ChantContext ctxt,
    String text,
    LyricType proposedLyricType,
    ChantNotationElement notation,
    List<ChantNotationElement> notations,
    List<int> sourceIndices,
  ) {
    final lyrics = <Lyric>[];

    // an extension to gabc: multiple lyrics per syllable can be separated by a |
    final lyricTexts = text.split('|');

    for (var i = 0; i < lyricTexts.length; i++) {
      var lyricText = lyricTexts[i];
      var lyricType = proposedLyricType;
      var sourceIndex = sourceIndices.elementAtOrNull(i) ?? sourceIndices.last;
      var controlsLength = 0;
      var clear = false;
      double? protrusionFactor;
      int? protrusionTextIndex;
      final sourceLyricText = lyricText;
      final controlMatches = _lyricControlRegex.allMatches(sourceLyricText);
      if (controlMatches.isNotEmpty) {
        final buffer = StringBuffer();
        var previousEnd = 0;
        for (final match in controlMatches) {
          buffer.write(sourceLyricText.substring(previousEnd, match.start));
          if (_lyricClearRegex.hasMatch(match[0]!)) {
            clear = true;
          } else if (protrusionTextIndex == null) {
            protrusionFactor = match[1] == null
                ? null
                : double.parse(match[1]!);
            protrusionTextIndex = match.start - controlsLength;
          }
          controlsLength += match[0]!.length;
          previousEnd = match.end;
        }
        buffer.write(sourceLyricText.substring(previousEnd));
        lyricText = buffer.toString();
        var leadingControlsLength = 0;
        for (final match in controlMatches) {
          if (match.start != leadingControlsLength) break;
          leadingControlsLength = match.end;
        }
        sourceIndex += leadingControlsLength;
      }

      if (i > 0) {
        if (RegExp(r'\s$').hasMatch(lyricText)) {
          lyricText = lyricText.replaceAll(RegExp(r'\s+$'), '');
          lyricType = LyricType.endingSyllable;
        } else {
          lyricType = LyricType.middleSyllable;
        }
      }

      // gabc allows lyrics to indicate the centering part of the text by
      // using braces to indicate how to center the lyric.
      var lyricTextWithoutVTags = lyricText;
      final vtags = <int, int>{};
      final vtagRegex = RegExp(r'<v>[\s\S]*?<\/v>');
      Match? vMatch;
      while ((vMatch = vtagRegex.firstMatch(lyricTextWithoutVTags)) != null) {
        final m = vMatch!;
        final index = m.start;
        final length = m[0]!.length;
        vtags[index] = length;
        lyricTextWithoutVTags =
            lyricTextWithoutVTags.substring(0, index) +
            lyricTextWithoutVTags.substring(index + length);
      }
      var centerStartIndex = lyricTextWithoutVTags.indexOf('{');
      var centerLength = 0;

      if (centerStartIndex >= 0) {
        final indexClosingBracket = lyricTextWithoutVTags.indexOf('}');

        if (indexClosingBracket >= 0 &&
            indexClosingBracket > centerStartIndex) {
          int getTrueIndex(int indexWithoutVTags) {
            var accum = 0;
            for (final index in vtags.keys) {
              if (indexWithoutVTags >= index) {
                accum += vtags[index]!;
              } else {
                break;
              }
            }
            return indexWithoutVTags + accum;
          }

          centerStartIndex = getTrueIndex(centerStartIndex);
          final trueClosingBracket = getTrueIndex(indexClosingBracket);
          centerLength = trueClosingBracket - centerStartIndex - 1;

          // strip out the brackets:
          lyricText =
              lyricText.substring(0, centerStartIndex) +
              lyricText.substring(centerStartIndex + 1, trueClosingBracket) +
              lyricText.substring(trueClosingBracket + 1);
          if (protrusionTextIndex != null &&
              protrusionTextIndex > centerStartIndex) {
            protrusionTextIndex -= protrusionTextIndex > trueClosingBracket
                ? 2
                : 1;
          }
        } else {
          centerStartIndex = -1;
        }
      }

      final lyric = makeLyric(
        ctxt,
        lyricText,
        lyricType,
        notation,
        notations,
        sourceIndex,
      );

      if (centerStartIndex >= 0) {
        // update indices in case there had been any tags, etc.
        var textIndex = 0;
        var centerEndIndex = -1;
        for (final span in lyric.spans) {
          if (centerStartIndex >= span.index &&
              centerStartIndex <= span.index + span.text.length) {
            centerEndIndex = centerStartIndex + centerLength;
            centerStartIndex += textIndex - span.index;
          }
          if (centerEndIndex >= 0 &&
              centerEndIndex >= span.index &&
              centerEndIndex <= span.index + span.text.length) {
            centerEndIndex += textIndex - span.index;
            centerLength = centerEndIndex - centerStartIndex;
            centerEndIndex = -1;
            break;
          }
          textIndex += span.text.length;
        }
        if (centerEndIndex >= 0) {
          centerEndIndex = textIndex;
          centerLength = centerEndIndex - centerStartIndex;
        }
      }

      // if we have manual lyric centering, then set it now
      if (centerStartIndex >= 0) {
        lyric.centerStartIndex = centerStartIndex;
        lyric.centerLength = centerLength;
      }

      lyric.clear = clear;
      if (protrusionTextIndex != null) {
        lyric.protrusion = LyricProtrusion(
          factor: protrusionFactor,
          textIndex: _lyricTextIndex(ctxt, lyric, protrusionTextIndex),
        );
      }
      lyrics.add(lyric);
    }
    notation.lyrics = lyrics;
    return lyrics;
  }

  static Lyric makeLyric(
    ChantContext ctxt,
    String text,
    LyricType lyricType,
    ChantNotationElement notation,
    List<ChantNotationElement> notations,
    int sourceIndex,
  ) {
    var elides = false;
    var forceConnector = false;
    var preventConnector = false;
    if (text.length > 1) {
      final lastChar = text.substring(text.length - 1);
      if (lastChar == '-') {
        forceConnector = true;
        if (lyricType == LyricType.endingSyllable) {
          lyricType = LyricType.middleSyllable;
        } else if (lyricType == LyricType.singleSyllable) {
          lyricType = LyricType.beginningSyllable;
        }
        text = text.substring(0, text.length - 1);
      } else if (lastChar == ' ') {
        if (lyricType == LyricType.middleSyllable) {
          lyricType = LyricType.endingSyllable;
        } else if (lyricType == LyricType.beginningSyllable) {
          lyricType = LyricType.singleSyllable;
        }
        text = text.substring(0, text.length - 1);
      } else if (lastChar == '—' || lastChar == '–') {
        // Keep the dash in the lyric, but suppress the following connector.
        preventConnector = true;
      } else if (RegExp(r'<\/i>$').hasMatch(text)) {
        // must be an elision
        elides = true;
      }
    }

    if (RegExp(r'^(?:[*†]+|i+j|\d+)\.?$').hasMatch(text)) {
      lyricType = LyricType.directive;
    }

    final lyric = Lyric(
      ctxt,
      text,
      lyricType,
      notation,
      notations,
      sourceIndex,
    );
    lyric.elidesToNext = elides;
    if (forceConnector) lyric.setForceConnector(true);
    if (preventConnector) lyric.setPreventConnector(true);

    return lyric;
  }

  /// Takes a string of gabc notations and creates exsurge objects out of them.
  /// Returns an array of notations.
  static List<ChantNotationElement> parseNotations(
    ChantContext ctxt,
    String? data,
    int sourceIndex,
    int? insertionIndex,
  ) {
    // if there is no data, then this must be a text only object
    if (data == null || data.isEmpty) {
      return [TextOnly(sourceIndex, 0)];
    }

    final baseSourceIndex = sourceIndex;
    var sourceLength = 0;
    final notations = <ChantNotationElement>[];
    var notes = <Note>[];
    var trailingSpace = TrailingSpace.defaultTrailingSpace;
    var endsWithSpace = false;

    void addToLastSourceGabc(String gabc) {
      if (notes.isNotEmpty) notes.last.sourceGabc += gabc;
    }

    void addNotation(ChantNotationElement? notation, RegExpMatch? match) {
      if (notes.isNotEmpty) {
        final neumes = createNeumesFromNotes(ctxt, notes, trailingSpace);
        for (var i = 0; i < neumes.length; i++) {
          notations.add(neumes[i]);
        }
        notes = [];
      }

      // trailingSpaceIsDefault = true;
      trailingSpace = TrailingSpace.defaultTrailingSpace;

      if (notation != null) {
        final prevNotation = notations.isNotEmpty
            ? notations[notations.length - 1]
            : null;
        notation.sourceIndex = sourceIndex;
        if (match != null) {
          notation.sourceGabc = match[0]!;
          notation.sourceLength = match[0]!.length;
        }
        if (notation is Clef) {
          ctxt.activeClef = notation;
          if (prevNotation != null &&
              prevNotation.trailingSpace.isDefault &&
              prevNotation is Divider) {
            prevNotation.trailingSpace = TrailingSpace.forAccidental;
          }
        } else if (notation is Accidental) {
          ctxt.activeClef?.activeAccidental = notation;
        } else if (notation.trailingSpace.isDefault && notation is Custos) {
          notation.trailingSpace = TrailingSpace.forAccidental;
        } else if (notation case Divider d when d.resetsAccidentals) {
          ctxt.activeClef?.resetAccidentals();
        }

        notations.add(notation);
      }
    }

    for (final match in _notationsRegex.allMatches(data)) {
      sourceIndex = baseSourceIndex + match.start;
      sourceLength = match[0]!.length;
      var atom = match[0]!;
      final bar = match[_notationsRegexGroupBar];

      var barWithCarryover = bar != null && bar.endsWith('_');
      if (barWithCarryover) {
        atom = atom.substring(0, atom.length - 1);
      }

      if (atom == ' ' || atom.startsWith('/')) {
        endsWithSpace = endsWithSpace || notes.isNotEmpty;
      } else {
        endsWithSpace = false;
      }

      switch (atom) {
        case ',':
          addNotation(QuarterBar(hasCarryover: barWithCarryover), match);
          break;
        case '`':
          addNotation(Virgula(hasCarryover: barWithCarryover), match);
          break;
        case ';':
          addNotation(HalfBar(hasCarryover: barWithCarryover), match);
          break;
        case ';1':
        case ';2':
        case ';3':
        case ';4':
        case ';5':
        case ';6':
        case ';7':
        case ';8':
        case ',1':
        case ',2':
        case ',3':
        case ',4':
        case ',5':
        case ',6':
        case ',7':
        case ',8':
          addNotation(DominicanBar(int.parse(atom[1])), match);
          break;
        case ':':
          addNotation(FullBar(hasCarryover: barWithCarryover), match);
          break;
        case '::':
          addNotation(DoubleBar(), match);
          break;

        case 'c1':
        case 'c2':
        case 'c3':
        case 'c4':
        case 'c5':
          final clef = DoClef(
            staffPosition: 2 * int.parse(atom[1]) - 1,
            octave: 2,
          );
          ctxt.activeClef = clef;
          addNotation(clef, match);
          break;
        case 'f1':
        case 'f2':
        case 'f3':
        case 'f4':
        case 'f5':
          final clef = FaClef(
            staffPosition: 2 * int.parse(atom[1]) - 1,
            octave: 2,
          );
          ctxt.activeClef = clef;
          addNotation(clef, match);
          break;
        case 'treble1':
        case 'treble2':
        case 'treble3':
        case 'treble4':
        case 'treble5':
        case 'treble-1':
        case 'treble-2':
        case 'treble-3':
        case 'treble-4':
        case 'treble-5':
          final clef = TrebleClef(
            staffPosition: 2 * int.parse(atom[atom.length - 1]) - 1,
            octave: 2,
            small: atom.length > 6 && atom[6] == '-',
          );
          ctxt.activeClef = clef;
          addNotation(clef, match);
          break;
        case 'xp1':
        case 'xp2':
        case 'xp3':
        case 'xp4':
        case 'xp5':
        case 'xp-1':
        case 'xp-2':
        case 'xp-3':
        case 'xp-4':
        case 'xp-5':
          final clef = ChiRhoClef(
            staffPosition: 2 * int.parse(atom[atom.length - 1]) - 1,
            octave: 2,
            sans: atom.length > 3 && atom[atom.length - 2] == '-',
          );
          ctxt.activeClef = clef;
          addNotation(clef, match);
          break;
        case 'cb1':
        case 'cb2':
        case 'cb3':
        case 'cb4':
        case 'cb5':
          {
            final line = 2 * int.parse(atom[2]) - 1;
            final clef = DoClef(
              staffPosition: line,
              octave: 2,
              defaultAccidental: Accidental(
                staffPosition: line - 1,
                accidentalType: AccidentalType.flat,
              ),
            );
            ctxt.activeClef = clef;
            addNotation(clef, match);
          }
          break;

        case 'z':
          addNotation(ChantLineBreak(true), match);
          break;
        case 'Z':
          addNotation(ChantLineBreak(false), match);
          break;
        case 'z0':
          addNotation(Custos(auto: true), match);
          break;

        case '!':
          trailingSpace = TrailingSpace.multiple(0);
          addToLastSourceGabc(atom);
          addNotation(null, match);
          break;
        case ' ':
          trailingSpace = TrailingSpace.multiple(2);
          addToLastSourceGabc(atom);
          addNotation(null, match);
          break;

        default:
          if (atom[0] == '/') {
            final trailingSpaceMatch = _trailingSpaceSpec.firstMatch(atom)!;
            final cuts = trailingSpaceMatch.namedGroup('cuts')!.length;
            final half = trailingSpaceMatch.namedGroup('half') != null;
            final factor = trailingSpaceMatch.namedGroup('factor');
            final multiplier = half
                ? 0.5
                : double.tryParse(factor ?? '') ?? cuts.toDouble();
            final previousNotation = notations.lastOrNull;
            if (notes.isEmpty &&
                match.start > 0 &&
                data[match.start - 1] == '!' &&
                previousNotation is Neume) {
              previousNotation.trailingSpace = TrailingSpace.multiple(
                multiplier,
              );
            }
            trailingSpace = TrailingSpace.multiple(multiplier);
            addToLastSourceGabc(atom);
            addNotation(null, match);
          } else if (atom.length > 1 && atom.endsWith('+')) {
            final custos = Custos();
            setStaffPositionAndOffset(custos, atom, ctxt.activeClef!);
            addNotation(custos, match);
          } else if (atom.length > 1 && RegExp(r'[xXyY#]').hasMatch(atom[1])) {
            AccidentalType accidentalType;
            switch (atom[1]) {
              case 'y':
              case 'Y':
                accidentalType = AccidentalType.natural;
                break;
              case '#':
                accidentalType = AccidentalType.sharp;
                break;
              default:
                accidentalType = AccidentalType.flat;
                break;
            }

            final noteArray = <Note>[];
            createNoteFromData(
              ctxt,
              ctxt.activeClef as Clef,
              atom,
              noteArray,
              sourceIndex,
            );
            final accidental = Accidental(
              staffPosition: noteArray[0].staffPosition,
              accidentalType: accidentalType,
              soft:
                  atom[1] == 'X' ||
                  atom[1] == 'Y' ||
                  (atom.length > 2 && atom[1] == '#' && atom[2] == '#'),
            );
            accidental.pitch = (ctxt.activeClef as Clef).staffPositionToPitch(
              noteArray[0].staffPosition,
            );
            accidental.sourceIndex = sourceIndex;
            accidental.sourceLength = sourceLength;
            accidental.trailingSpace = TrailingSpace.forAccidental;

            (ctxt.activeClef as Clef).activeAccidental = accidental;

            addNotation(accidental, match);
          } else if (atom.length > 1 && atom[0] == '{') {
            trailingSpace = TrailingSpace.zero;
            addNotation(null, match);
            final bracketedNotations = parseNotations(
              ctxt,
              match[_notationsRegexGroupInsideBraces],
              sourceIndex + 1,
              null,
            );
            for (final neume in bracketedNotations) {
              neume.hasNoWidth = true;
              neume.firstWithNoWidth = bracketedNotations[0];
            }
            notations.addAll(bracketedNotations);
          } else {
            if (insertionIndex == -1) {
              trailingSpace = TrailingSpace.multiple(1);
              addNotation(null, match);
            }
            createNoteFromData(
              ctxt,
              ctxt.activeClef as Clef,
              atom,
              notes,
              sourceIndex,
            );
            if (insertionIndex != null) insertionIndex--;
          }
          break;
      }
    }

    addNotation(null, null);

    // Keep trailing slash or space width, but let the next syllable start a
    // new line as usual rather than treating this as a fallback break.
    if (endsWithSpace && notations.isNotEmpty) {
      final lastNotation = notations.last;
      lastNotation.keepWithNext = false;
      lastNotation.allowLineBreakBeforeNext = false;
    }

    return notations;
  }

  /// Creates neumes from a list of notes using a finite state machine.
  static List<Neume> createNeumesFromNotes(
    ChantContext ctxt,
    List<Note> notes,
    TrailingSpace finalTrailingSpace,
  ) {
    final neumes = <Neume>[];
    var firstNoteIndex = 0;
    var currNoteIndex = 0;

    late NeumeState unknownState;

    NeumeState createNeume(
      Neume neume,
      bool includeCurrNote, [
      bool includePrevNote = true,
    ]) {
      int lastNoteIndex;
      if (includeCurrNote) {
        lastNoteIndex = currNoteIndex;
      } else if (includePrevNote) {
        lastNoteIndex = currNoteIndex - 1;
      } else {
        lastNoteIndex = currNoteIndex - 2;
      }

      if (lastNoteIndex < 0) return unknownState;

      while (firstNoteIndex <= lastNoteIndex) {
        final note = notes[firstNoteIndex++];
        neume.addNote(note);
        if (note.alText != null) {
          if (neume.alText.isEmpty) neume.alText = [];
          neume.alText.add(note.alText!);
        }
      }

      neumes.add(neume);

      if (includeCurrNote == false) {
        currNoteIndex--;

        if (includePrevNote == false) currNoteIndex--;

        neume.keepWithNext = true;
        if (notes[currNoteIndex + 1].shape == NoteShape.quilisma) {
          neume.trailingSpace = TrailingSpace.zero;
        } else {
          neume.trailingSpace = TrailingSpace.multiple(1);
          neume.allowLineBreakBeforeNext = true;
        }
      }

      return unknownState;
    }

    unknownState = UnknownState(createNeume);

    NeumeState state = unknownState;

    while (currNoteIndex < notes.length) {
      final prevNote = currNoteIndex > 0 ? notes[currNoteIndex - 1] : null;
      final currNote = notes[currNoteIndex];

      state = state.handle(
        currNote,
        prevNote,
        notes.length - 1 - currNoteIndex,
      );

      if (currNoteIndex == notes.length - 1 && state != unknownState) {
        createNeume(state.neume(), true);
      }

      currNoteIndex++;
    }

    if (neumes.isNotEmpty) {
      if (!finalTrailingSpace.isDefault) {
        neumes[neumes.length - 1].trailingSpace = finalTrailingSpace;
        neumes[neumes.length - 1].keepWithNext = true;

        if (finalTrailingSpace(ctxt) > 0) {
          neumes[neumes.length - 1].allowLineBreakBeforeNext = true;
          neumes[neumes.length - 1].keepWithNext = true;
        }
      }
    }

    return neumes;
  }

  /// Appends any notes created to the notes array argument.
  static void createNoteFromData(
    ChantContext ctxt,
    Clef clef,
    String data,
    List<Note> notes,
    int sourceIndex,
  ) {
    var note = Note();
    note.sourceIndex = sourceIndex;
    note.sourceGabc = data;

    if (data.isEmpty) throw 'Invalid note data: $data';

    if (data[0] == '@') {
      note.suppressVirga = true;
      data = data.substring(1);
    }

    if (data[0] == '-') {
      note.liquescent = LiquescentType.initioDebilis.value;
      data = data.substring(1);
    }

    if (data.isEmpty) throw 'Invalid note data: $data';

    if (data[0] == data[0].toUpperCase()) {
      note.shape = NoteShape.inclinatum;
    }

    setStaffPositionAndOffset(note, data, clef);
    note.pitch = _pitchForNote(clef, note);

    var episemaNoteIndex = notes.length;
    Note episemaNote = note;

    for (var i = 1; i < data.length; i++) {
      final c = data[i];
      var lookahead = '\x00';

      var haveLookahead = i + 1 < data.length;
      if (haveLookahead) lookahead = data[i + 1];

      switch (c) {
        case '.':
          if (note.morae.isNotEmpty && notes.isNotEmpty) {
            final previousNote = notes.last;
            final previousMora = note.morae.last;
            previousMora.note = previousNote;
          }

          final mora = Mora(ctxt, note);
          mora.sourceIndex = sourceIndex + i;
          mora.sourceLength =
              haveLookahead && (lookahead == '0' || lookahead == '1') ? 2 : 1;
          if (haveLookahead && lookahead == '1') {
            mora.positionHint = MarkingPositionHint.above;
          } else if (haveLookahead && lookahead == '0') {
            mora.positionHint = MarkingPositionHint.below;
          }

          note.morae.add(mora);
          break;

        case '_':
          var episemaHadModifier = false;

          final episemaStart = i;
          final episema = HorizontalEpisema(episemaNote);
          while (haveLookahead) {
            if (lookahead == '0') {
              episema.positionHint = MarkingPositionHint.below;
            } else if (lookahead == '1') {
              episema.positionHint = MarkingPositionHint.above;
            } else if (lookahead == '2') {
              episema.terminating = true;
            } else if (lookahead == '3') {
              episema.alignment = HorizontalEpisemaAlignment.left;
            } else if (lookahead == '4') {
              episema.alignment = HorizontalEpisemaAlignment.center;
            } else if (lookahead == '5') {
              episema.alignment = HorizontalEpisemaAlignment.right;
            } else {
              break;
            }

            if (episema.alignment != HorizontalEpisemaAlignment.defaultValue &&
                episema.positionHint != MarkingPositionHint.below) {
              episemaHadModifier = true;
            }

            i++;
            haveLookahead = i + 1 < data.length;

            if (haveLookahead) lookahead = data[i + 1];
          }

          episema.sourceIndex = sourceIndex + episemaStart;
          episema.sourceLength = i - episemaStart + 1;

          episemaNote.episemata.add(episema);

          if (episemaNote == note && episemaHadModifier) {
            episemaNote = note;
          } else if (episemaNoteIndex > 0 && notes.isNotEmpty) {
            episemaNote = notes[--episemaNoteIndex];
          }

          break;

        case "'":
          final ictus = Ictus(ctxt, note);
          if (haveLookahead && lookahead == '1') {
            ictus.positionHint = MarkingPositionHint.above;
          } else if (haveLookahead && lookahead == '0') {
            ictus.positionHint = MarkingPositionHint.below;
          } else if (note.shape == NoteShape.virga) {
            ictus.positionHint = MarkingPositionHint.above;
          }

          note.ictus = ictus;
          break;

        case '|':
          note.inclinataFlags++;
          break;

        case 'r':
          if (haveLookahead && RegExp(r'[0-5]').hasMatch(lookahead)) {
            switch (lookahead) {
              case '0':
                note.shapeModifiers = combineFlags(
                  note.shapeModifiers,
                  NoteShapeModifiers.cavum,
                );
                note.shapeModifiers = combineFlags(
                  note.shapeModifiers,
                  NoteShapeModifiers.linea,
                );
                break;
              case '1':
                note.accent = Accent(
                  ctxt,
                  note,
                  glyphCode: GlyphCode.acuteAccent,
                );
                break;
              case '2':
                note.accent = Accent(
                  ctxt,
                  note,
                  glyphCode: GlyphCode.graveAccent,
                );
                break;
              case '3':
                note.accent = Accent(ctxt, note, glyphCode: GlyphCode.circle);
                break;
              case '4':
                note.accent = Accent(
                  ctxt,
                  note,
                  glyphCode: GlyphCode.semicircle,
                );
                break;
              case '5':
                note.accent = Accent(
                  ctxt,
                  note,
                  glyphCode: GlyphCode.reversedSemicircle,
                );
                break;
            }
            i++;
          } else {
            note.shapeModifiers = combineFlags(
              note.shapeModifiers,
              NoteShapeModifiers.cavum,
            );
          }
          break;

        case 'R':
          note.shapeModifiers = combineFlags(
            note.shapeModifiers,
            NoteShapeModifiers.linea,
          );
          break;

        case 's':
          if (note.shape == NoteShape.stropha) {
            final newNote = Note();
            newNote.sourceIndex = sourceIndex + i;
            newNote.sourceGabc = 's';
            newNote.staffPosition = note.staffPosition;
            newNote.pitch = note.pitch;
            notes.add(note);
            note = newNote;
            episemaNoteIndex++;
          }
          note.shape = NoteShape.stropha;
          break;

        case 'v':
          if (note.shape == NoteShape.virga) {
            final newNote = Note();
            newNote.sourceIndex = sourceIndex + i;
            newNote.sourceGabc = 'v';
            newNote.staffPosition = note.staffPosition;
            newNote.pitch = note.pitch;
            notes.add(note);
            note = newNote;
            episemaNoteIndex++;
          }
          note.shape = NoteShape.virga;
          break;

        case 'V':
          note.shape = NoteShape.virga;
          note.shapeModifiers = combineFlags(
            note.shapeModifiers,
            NoteShapeModifiers.reverse,
          );
          break;

        case 'w':
          note.shape = NoteShape.quilisma;
          break;

        case 'o':
          note.shape = NoteShape.oriscus;
          if (haveLookahead && lookahead == '<') {
            note.shapeModifiers = combineFlags(
              note.shapeModifiers,
              NoteShapeModifiers.ascending,
            );
            i++;
          } else if (haveLookahead && lookahead == '>') {
            note.shapeModifiers = combineFlags(
              note.shapeModifiers,
              NoteShapeModifiers.descending,
            );
            i++;
          }
          break;

        case 'O':
          note.shape = NoteShape.oriscus;
          if (haveLookahead && lookahead == '<') {
            note.shapeModifiers =
                note.shapeModifiers |
                NoteShapeModifiers.ascending.value |
                NoteShapeModifiers.stemmed.value;
            i++;
          } else if (haveLookahead && lookahead == '>') {
            note.shapeModifiers =
                note.shapeModifiers |
                NoteShapeModifiers.descending.value |
                NoteShapeModifiers.stemmed.value;
            i++;
          } else {
            note.shapeModifiers = combineFlags(
              note.shapeModifiers,
              NoteShapeModifiers.stemmed,
            );
          }
          break;

        case '~':
          if (note.shape == NoteShape.inclinatum) {
            note.liquescent = combineFlags(
              note.liquescent,
              LiquescentType.small,
            );
          } else if (note.shape == NoteShape.oriscus) {
            note.liquescent = combineFlags(
              note.liquescent,
              LiquescentType.large,
            );
          } else {
            note.liquescent = combineFlags(
              note.liquescent,
              LiquescentType.small,
            );
          }
          break;
        case '<':
          note.liquescent = combineFlags(
            note.liquescent,
            LiquescentType.ascending,
          );
          break;
        case '>':
          note.liquescent = combineFlags(
            note.liquescent,
            LiquescentType.descending,
          );
          break;

        case 'x':
        case 'X':
          if (note.pitch!.step == Step.mi) {
            note.pitch = Pitch(Step.me.value, note.pitch!.octave);
          } else if (note.pitch!.step == Step.ti) {
            note.pitch = Pitch(Step.te.value, note.pitch!.octave);
          }
          break;
        case 'y':
        case 'Y':
          if (note.pitch!.step == Step.te) {
            note.pitch = Pitch(Step.ti.value, note.pitch!.octave);
          } else if (note.pitch!.step == Step.me) {
            note.pitch = Pitch(Step.mi.value, note.pitch!.octave);
          } else if (note.pitch!.step == Step.du) {
            note.pitch = Pitch(Step.ut.value, note.pitch!.octave);
          } else if (note.pitch!.step == Step.fu) {
            note.pitch = Pitch(Step.fa.value, note.pitch!.octave);
          }
          break;
        case '#':
          if (note.pitch!.step == Step.ut) {
            note.pitch = Pitch(Step.du.value, note.pitch!.octave);
          } else if (note.pitch!.step == Step.fa) {
            note.pitch = Pitch(Step.fu.value, note.pitch!.octave);
          }
          break;

        case '[':
          final startIndex = ++i;
          while (i < data.length && data[i] != ']') {
            i++;
          }

          processInstructionForNote(
            ctxt,
            note,
            data.substring(startIndex, i),
            startIndex,
          );
          break;
      }
    }

    if (needToEndBrace != null &&
        note.braceStart == null &&
        note.braceEnd == null &&
        !RegExp(r'[xXyY#]').hasMatch(data[data.length - 1])) {
      note.braceEnd = BracePoint(
        note,
        needToEndBrace!.isAbove,
        needToEndBrace!.shape,
        needToEndBrace!.attachment == BraceAttachment.left
            ? BraceAttachment.right
            : BraceAttachment.left,
      );
      (note.braceEnd as BracePoint).automatic = true;
      needToEndBrace = null;
    }

    notes.add(note);
  }

  /// Processes a special gabc instruction found between [ and ] after notes.
  /// Currently only brace instructions and choral signs are supported.
  static void processInstructionForNote(
    ChantContext ctxt,
    Note note,
    String instruction,
    int sourceIndexOffset,
  ) {
    var results = _bracketedCommandRegex.firstMatch(instruction);
    if (results == null) return;
    final cmd = results.group(1)!;
    final data = results.group(2)!;
    switch (cmd) {
      case 'cs':
        note.choralSign = ChoralSign(
          ctxt,
          data,
          note,
          (note.sourceIndex ?? 0) + sourceIndexOffset,
        );
        return;
      case 'alt':
        note.alText = AboveLinesText(
          ctxt,
          data,
          note,
          (note.sourceIndex ?? 0) + sourceIndexOffset,
        );
        return;
    }

    results = _braceSpecRegex.firstMatch(instruction);
    if (results == null) return;

    final above = results.group(1) == 'o';
    var shape = BraceShape.curlyBrace;

    switch (results.group(2)) {
      case 'b':
        shape = BraceShape.roundBrace;
        break;
      case 'cb':
        shape = BraceShape.curlyBrace;
        break;
      case 'cba':
        shape = BraceShape.accentedCurlyBrace;
        break;
    }

    final attachmentPoint = results.group(3) == '1'
        ? BraceAttachment.left
        : BraceAttachment.right;

    if (results.group(4) == '{' || results.group(5) != null) {
      note.braceStart = BracePoint(note, above, shape, attachmentPoint);
    } else {
      note.braceEnd = BracePoint(note, above, shape, attachmentPoint);
    }

    if (results.group(5) != null) {
      (note.braceStart as BracePoint).automatic = true;
      needToEndBrace = note.braceStart;
    }
  }

  static List<List<Syllable>> parseSource(String gabcSource) {
    return parseWords(splitWords(gabcSource));
  }

  /// Takes raw gabc text source and parses it into words.
  static List<String> splitWords(String gabcNotations) {
    // A new word starts after `)` followed by whitespace \s. The lookahead must
    // accept lyric text containing spaces so it scans any non-`)` characters
    // including spaces up to the next `(` or end. Also handle empty syllables.
    final wordDelimiter = RegExp(
      r'(?<=\)(?:<\/(?:eu|nlba)>)*\s{1,8})(?=(?:\()|(?:[^\)\s][^\)]*(?:\(|$)))',
    );
    return gabcNotations.split(wordDelimiter);
  }

  /// [gabcWords] is an array of strings, e.g., the result of [splitWords].
  static List<List<Syllable>> parseWords(List<String> gabcWords) {
    final words = <List<Syllable>>[];
    int sourceIndex = 0;
    for (final word in gabcWords) {
      words.add(parseWord(word, sourceIndex));
      sourceIndex += word.length;
    }
    return words;
  }

  /// Returns an array of [Syllable], each with notations and lyrics.
  static List<Syllable> parseWord(String gabcWord, int sourceIndex) {
    final syllables = <Syllable>[];

    for (final match in _syllablesRegex.allMatches(gabcWord)) {
      final rawLyrics = match.group(1)!;
      final lyrics = rawLyrics.trim().split('|');
      final notations = match.group(2);

      syllables.add(
        Syllable(
          rawNotations: notations ?? '',
          rawLyrics: rawLyrics,
          lyrics: lyrics,
          notations: [],
          sourceIndex: sourceIndex + match.start,
        ),
      );
    }

    return syllables;
  }

  /// Converts a gabc height letter (a through m) to an exsurge staff
  /// position.
  static int gabcHeightToExsurgeHeight(String gabcHeight) {
    return gabcHeight.toLowerCase().codeUnitAt(0) - 'c'.codeUnitAt(0);
  }

  /// Returns the staff position offset for a 0 or 9 modifier.
  static double getStaffPositionOffset(int staffPosition, String? zeroOrNine) {
    var offset = 0.0;
    if (zeroOrNine != null && RegExp(r'0|9').hasMatch(zeroOrNine)) {
      final basis = staffPosition % 2 != 0 ? 2 : 1;
      offset = (int.parse(zeroOrNine) != 0 ? basis : -basis) / 3;
    }
    return offset;
  }

  /// Sets the staffPosition and staffPositionOffset on [note] from the gabc
  /// atom [gabcAtom].
  static Pitch _pitchForNote(Clef clef, Note note) {
    if (clef case ChiRhoClef chiRho) {
      final basePosition =
          note.staffPosition - note.staffPositionOffset.round();
      return chiRho.pitchAtStaffPosition(
        basePosition + note.staffPositionOffset,
      );
    }
    return clef.staffPositionToPitch(
      (note.staffPosition - note.staffPositionOffset).round(),
    );
  }

  static void setStaffPositionAndOffset(
    dynamic note,
    String gabcAtom,
    Clef clef,
  ) {
    final staffPosition = gabcHeightToExsurgeHeight(gabcAtom[0]);
    var offset = 0.0;
    if (clef is ChiRhoClef) {
      var zeroOrNine = gabcAtom.length > 1 ? gabcAtom[1] : null;
      if (staffPosition % 2 == 0 && zeroOrNine != '9') {
        zeroOrNine = '0';
      }
      offset = getStaffPositionOffset(staffPosition, zeroOrNine);
    }
    if (note is Note) {
      note.staffPositionOffset = offset;
      note.staffPosition = staffPosition + offset.round();
    } else if (note is Custos) {
      note.staffPositionOffset = offset;
      note.staffPosition = staffPosition + offset.round();
    }
  }
}

/// Base class for neume-building states in the finite state machine used by
/// [Gabc.createNeumesFromNotes].
sealed class NeumeState {
  NeumeState(this.createNeume);

  final NeumeState Function(
    Neume neume,
    bool includeCurrNote, [
    bool includePrevNote,
  ])
  createNeume;

  Neume neume();
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining);
}

class UnknownState extends NeumeState {
  UnknownState(super.createNeume);

  @override
  Neume neume() => Punctum();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.shape == NoteShape.virga) {
      return VirgaState(createNeume);
    } else if (currNote.shape == NoteShape.stropha) {
      return ApostrophaState(createNeume);
    } else if (currNote.shape == NoteShape.oriscus) {
      return OriscusState(createNeume);
    } else if (currNote.shape == NoteShape.inclinatum) {
      return PunctaInclinataState(createNeume);
    } else if (hasFlag(currNote.shapeModifiers, NoteShapeModifiers.cavum)) {
      return createNeume(Punctum(), true);
    } else {
      return PunctumState(createNeume);
    }
  }
}

class PunctumState extends NeumeState {
  PunctumState(super.createNeume);

  @override
  Neume neume() => Punctum();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    final prev = prevNote!;
    if (currNote.shape != NoteShape.defaultShape ||
        prev.liquescent == LiquescentType.small.value) {
      final neume = Punctum();
      final state = createNeume(neume, false);
      if (currNote.staffPosition > prev.staffPosition &&
          (currNote.staffPosition % 2 == 1 ||
              prev.staffPosition != currNote.staffPosition - 1 ||
              prev.morae.isEmpty)) {
        neume.trailingSpace = TrailingSpace.zero;
      }
      return state;
    }

    if (currNote.staffPosition > prev.staffPosition) {
      if (currNote.ictus != null) {
        currNote.ictus!.positionHint = MarkingPositionHint.above;
      }
      return PodatusState(createNeume);
    } else if (currNote.staffPosition < prev.staffPosition) {
      if (prev.ictus != null) {
        prev.ictus!.positionHint = MarkingPositionHint.above;
      }
      if (currNote.shape == NoteShape.inclinatum) {
        return ClimacusState(createNeume);
      } else {
        return ClivisState(createNeume);
      }
    } else if (prev.morae.isEmpty) {
      return DistrophaState(createNeume);
    }
    return createNeume(Punctum(), false);
  }
}

class PunctaInclinataState extends NeumeState {
  PunctaInclinataState(super.createNeume);

  @override
  Neume neume() => PunctaInclinata();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.shape != NoteShape.inclinatum) {
      return createNeume(PunctaInclinata(), false);
    } else {
      return this;
    }
  }
}

class OriscusState extends NeumeState {
  OriscusState(super.createNeume);

  @override
  Neume neume() => Oriscus();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.shape == NoteShape.defaultShape) {
      if (currNote.staffPosition > prevNote!.staffPosition) {
        prevNote.shapeModifiers = combineFlags(
          prevNote.shapeModifiers,
          NoteShapeModifiers.ascending,
        );
        return createNeume(PesQuassus(), true);
      } else if (currNote.staffPosition < prevNote.staffPosition) {
        prevNote.shapeModifiers = combineFlags(
          prevNote.shapeModifiers,
          NoteShapeModifiers.descending,
        );
        return createNeume(Clivis(), true);
      }
    }
    final neume = Oriscus();
    final state = createNeume(neume, false);
    if (currNote.staffPosition > prevNote!.staffPosition &&
        (currNote.staffPosition % 2 == 1 ||
            prevNote.staffPosition != currNote.staffPosition - 1 ||
            prevNote.morae.isEmpty)) {
      neume.trailingSpace = TrailingSpace.zero;
    }
    return state;
  }
}

class PodatusState extends NeumeState {
  PodatusState(super.createNeume);

  @override
  Neume neume() => Podatus();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    final prev = prevNote!;
    if (currNote.staffPosition > prev.staffPosition) {
      if (currNote.ictus != null) {
        currNote.ictus!.positionHint = MarkingPositionHint.above;
      }
      if (prev.ictus != null) {
        prev.ictus!.positionHint = MarkingPositionHint.below;
      }

      if (prev.shape == NoteShape.oriscus) {
        return SalicusState(createNeume);
      } else {
        return ScandicusState(createNeume);
      }
    } else if (currNote.staffPosition < prev.staffPosition) {
      if (currNote.shape == NoteShape.inclinatum) {
        return PesSubpunctisState(createNeume);
      } else {
        return TorculusState(createNeume, prev);
      }
    } else {
      return createNeume(Podatus(), false);
    }
  }
}

class ClivisState extends NeumeState {
  ClivisState(super.createNeume);

  @override
  Neume neume() => Clivis();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    final prev = prevNote!;
    if (currNote.shape == NoteShape.defaultShape &&
        currNote.staffPosition > prev.staffPosition) {
      if (currNote.ictus != null) {
        currNote.ictus!.positionHint = MarkingPositionHint.above;
      }
      return PorrectusState(createNeume);
    } else if (currNote.staffPosition < prev.staffPosition &&
        hasFlag(currNote.liquescent, LiquescentType.small)) {
      return createNeume(Ancus(), true);
    } else {
      return createNeume(Clivis(), false);
    }
  }
}

class ClimacusState extends NeumeState {
  ClimacusState(super.createNeume);

  @override
  Neume neume() => Climacus();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.shape != NoteShape.inclinatum) {
      return createNeume(Climacus(), false);
    } else {
      return this;
    }
  }
}

class PorrectusState extends NeumeState {
  PorrectusState(super.createNeume);

  @override
  Neume neume() => Porrectus();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.shape == NoteShape.defaultShape &&
        currNote.staffPosition < prevNote!.staffPosition) {
      return createNeume(PorrectusFlexus(), true);
    } else {
      return createNeume(Porrectus(), false);
    }
  }
}

class PesSubpunctisState extends NeumeState {
  PesSubpunctisState(super.createNeume);

  @override
  Neume neume() => PesSubpunctis();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.shape != NoteShape.inclinatum) {
      return createNeume(PesSubpunctis(), false);
    } else {
      return this;
    }
  }
}

class SalicusState extends NeumeState {
  SalicusState(super.createNeume);

  @override
  Neume neume() => Salicus();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.staffPosition < prevNote!.staffPosition) {
      return SalicusFlexusState(createNeume);
    } else {
      return createNeume(Salicus(), false);
    }
  }
}

class SalicusFlexusState extends NeumeState {
  SalicusFlexusState(super.createNeume);

  @override
  Neume neume() => SalicusFlexus();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    return createNeume(SalicusFlexus(), false);
  }
}

class ScandicusState extends NeumeState {
  ScandicusState(super.createNeume);

  @override
  Neume neume() => Scandicus();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (prevNote!.shape == NoteShape.virga &&
        currNote.shape == NoteShape.inclinatum &&
        currNote.staffPosition < prevNote.staffPosition) {
      return createNeume(Podatus(), false, false);
    } else if (currNote.shape == NoteShape.defaultShape &&
        currNote.staffPosition < prevNote.staffPosition) {
      return ScandicusFlexusState(createNeume);
    } else {
      return createNeume(Scandicus(), false);
    }
  }
}

class ScandicusFlexusState extends NeumeState {
  ScandicusFlexusState(super.createNeume);

  @override
  Neume neume() => ScandicusFlexus();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    return createNeume(ScandicusFlexus(), false);
  }
}

class VirgaState extends NeumeState {
  VirgaState(super.createNeume);

  @override
  Neume neume() => Virga();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.shape == NoteShape.inclinatum &&
        currNote.staffPosition < prevNote!.staffPosition) {
      return ClimacusState(createNeume);
    } else if (currNote.shape == NoteShape.virga &&
        currNote.staffPosition == prevNote?.staffPosition) {
      return BivirgaState(createNeume);
    } else {
      return createNeume(Virga(), false);
    }
  }
}

class BivirgaState extends NeumeState {
  BivirgaState(super.createNeume);

  @override
  Neume neume() => Bivirga();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.shape == NoteShape.virga &&
        currNote.staffPosition == prevNote!.staffPosition) {
      return createNeume(Trivirga(), true);
    } else {
      return createNeume(Bivirga(), false);
    }
  }
}

class ApostrophaState extends NeumeState {
  ApostrophaState(super.createNeume);

  @override
  Neume neume() => Apostropha();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.staffPosition == prevNote!.staffPosition) {
      return DistrophaState(createNeume);
    } else {
      return createNeume(Apostropha(), false);
    }
  }
}

class DistrophaState extends NeumeState {
  DistrophaState(super.createNeume);

  @override
  Neume neume() => Distropha();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.staffPosition == prevNote!.staffPosition) {
      if (prevNote.morae.isNotEmpty) {
        return createNeume(Distropha(), false);
      } else {
        return TristrophaState(createNeume);
      }
    } else {
      return createNeume(Apostropha(), false, false);
    }
  }
}

class TristrophaState extends NeumeState {
  TristrophaState(super.createNeume);

  @override
  Neume neume() => Tristropha();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    return createNeume(Distropha(), false, false);
  }
}

class TorculusState extends NeumeState {
  TorculusState(super.createNeume, this.upperNote);

  final Note upperNote;

  @override
  Neume neume() => Torculus();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.shape == NoteShape.defaultShape &&
        currNote.staffPosition > prevNote!.staffPosition) {
      if (upperNote.staffPosition - prevNote.staffPosition <= 4) {
        if (currNote.ictus != null) {
          currNote.ictus!.positionHint = MarkingPositionHint.above;
        }
        return TorculusResupinusState(createNeume);
      }
    }
    return createNeume(Torculus(), false);
  }
}

class TorculusResupinusState extends NeumeState {
  TorculusResupinusState(super.createNeume);

  @override
  Neume neume() => TorculusResupinus();

  @override
  NeumeState handle(Note currNote, Note? prevNote, int notesRemaining) {
    if (currNote.shape == NoteShape.defaultShape &&
        currNote.staffPosition < prevNote!.staffPosition) {
      return createNeume(TorculusResupinusFlexus(), true);
    } else {
      return createNeume(TorculusResupinus(), false);
    }
  }
}
