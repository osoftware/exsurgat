// ignore_for_file: avoid_print

import 'package:exsurgat/src/ast.dart';
import 'package:exsurgat/src/chant_context.dart';
import 'package:exsurgat/src/gabc.dart';
import 'package:flutter_test/flutter_test.dart';

/// Legacy sparse-row longest-common-substring diff, before prefix/suffix
/// trimming and reusable overlap buffers.
int _legacyDiffCost(List<Word> before, List<String> after) {
  final oldIndexMap = <String, List<int>>{};
  for (var i = 0; i < before.length; i++) {
    oldIndexMap.putIfAbsent(before[i].source, () => []).add(i);
  }

  var overlap = <int, int>{};
  var startOld = 0;
  var startNew = 0;
  var subLength = 0;

  for (var newIndex = 0; newIndex < after.length; newIndex++) {
    final nextOverlap = <int, int>{};
    final indices = oldIndexMap[after[newIndex]];
    if (indices != null) {
      for (final oldIndex in indices) {
        final length = (oldIndex == 0 ? 0 : overlap[oldIndex - 1] ?? 0) + 1;
        nextOverlap[oldIndex] = length;
        if (length > subLength) {
          subLength = length;
          startOld = oldIndex - subLength + 1;
          startNew = newIndex - subLength + 1;
        }
      }
    }
    overlap = nextOverlap;
  }

  if (subLength == 0) return before.length + after.length;
  return 1 +
      _legacyDiffCost(before.sublist(0, startOld), after.sublist(0, startNew)) +
      _legacyDiffCost(
        before.sublist(startOld + subLength),
        after.sublist(startNew + subLength),
      );
}

void main() {
  test('GABC diff microbenchmark', _runBenchmarks);
}

void _runBenchmarks() {
  const wordKinds = [
    'Ky(f)',
    'ri(gh)',
    'e(h.)',
    '(,)',
    '*(:)',
    'Ps.(::)',
    'B(d[cs:s][alt:t])',
  ];
  const wordCount = 1200;
  const iterations = 50;
  final tokens = <String>[
    '(c3)',
    for (var i = 0; i < wordCount; i++) wordKinds[i % wordKinds.length],
  ];
  final before = Gabc.fromSource(ChantContext(), tokens.join(' '));
  final scenarios = <String, int>{
    'early word edit': 3,
    'middle word edit': tokens.length ~/ 2,
    'late word edit': tokens.length - 2,
  };

  for (final scenario in scenarios.entries) {
    final changedTokens = tokens.toList();
    changedTokens[scenario.value] =
        wordKinds[(scenario.value + 2) % wordKinds.length];
    final after = Gabc.splitWords(changedTokens.join(' '));

    // Warm both implementations before timing their steady-state work.
    for (var i = 0; i < 5; i++) {
      Gabc.diffDescriptorsAndNewWords(before, after);
      _legacyDiffCost(before, after);
    }

    final optimizedWatch = Stopwatch()..start();
    var optimizedSink = 0;
    for (var i = 0; i < iterations; i++) {
      optimizedSink += Gabc.diffDescriptorsAndNewWords(before, after).length;
    }
    optimizedWatch.stop();

    final legacyWatch = Stopwatch()..start();
    var legacySink = 0;
    for (var i = 0; i < iterations; i++) {
      legacySink += _legacyDiffCost(before, after);
    }
    legacyWatch.stop();

    final speedup =
        legacyWatch.elapsedMicroseconds / optimizedWatch.elapsedMicroseconds;
    print(
      '${scenario.key}: $wordCount words, $iterations iterations; '
      'optimized ${optimizedWatch.elapsedMicroseconds} µs, '
      'legacy ${legacyWatch.elapsedMicroseconds} µs, '
      '${speedup.toStringAsFixed(1)}x; sinks $optimizedSink/$legacySink',
    );
    expect(optimizedSink, greaterThan(0));
    expect(legacySink, greaterThan(0));
  }
}
