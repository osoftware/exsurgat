import 'package:exsurgat/exsurgat.dart';
import 'package:flutter_test/flutter_test.dart';

import 'golden_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cases = <String, double>{
    'editable_with_selection': 600,
    'insertion_cursor_after_element': 600,
    'insertion_cursor_on_line': 300,
    'insertion_cursor_on_text_only': 600,
    'selected_porrectus': 600,
  };
  group('Canvas selection goldens', () {
    for (final entry in cases.entries) {
      test(entry.key, () async {
        await expectChantGoldenCase(
          entry.key,
          width: entry.value,
          configureContext: (context) {
            context.editable = entry.key == 'editable_with_selection';
          },
          afterLayout: (document) {
            final element = switch (entry.key) {
              'editable_with_selection' => const ElementSelection(
                indices: {-1, 1, 2, 7},
              ),
              'insertion_cursor_after_element' => const ElementSelection(
                insertion: {'afterElementIndex': 3},
              ),
              'insertion_cursor_on_line' => const ElementSelection(
                insertion: {'chantLine': 1},
              ),
              'insertion_cursor_on_text_only' => const ElementSelection(
                indices: {2},
              ),
              'selected_porrectus' => const ElementSelection(indices: {0, 4}),
              _ => throw StateError('Unknown case: ${entry.key}'),
            };
            document.score.updateSelection(Selection(element: element));
          },
        );
      });
    }
  });
}
