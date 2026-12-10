import 'package:flutter_test/flutter_test.dart';

import 'golden_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Rendering goldens', () {
    const cases = <String, double>{
      'single_notes': 600,
      'two_note_neumes': 600,
      'three_and_more_note_neumes': 600,
      'neume_variants': 600,
      'inclinata_with_stems': 600,
      'liquescents': 600,
      'staff_position_offsets': 600,
      'ledger_lines': 600,
      'episemata': 600,
      'morae': 600,
      'markings_on_porrectus_and_inclinata': 600,
      'ictus': 600,
      'accents_and_choral_signs': 600,
      'braces': 600,
      'brace_across_lines': 220,
      'accidentals': 600,
      'soft_accidentals': 600,
      'clefs': 600,
      'other_clefs': 600,
      'clef_changes': 300,
      'dividers': 600,
      'dividers_on_syllables': 600,
      'line_breaks_and_custodes': 600,
      'neume_spacing': 600,
      'zero_width_groups': 600,
      'lyric_markup': 600,
      'special_characters': 600,
      'lyric_connectors': 600,
      'lyric_centering': 600,
      'multiple_lyric_lines': 600,
      'directives': 600,
      'text_only_syllables': 600,
      'extra_text_only_lines': 300,
      'above_lines_text_and_translations': 600,
      'long_translation': 320,
      'line_breaks_in_text': 600,
      'elisions': 600,
      'unicode_and_escaping': 600,
      'kyrie': 600,
      'puer_natus_est': 600,
      'christus_factus_est': 600,
      'ad_te_levavi': 600,
      'salve_regina': 600,
      'header': 600,
    };
    for (final entry in cases.entries) {
      test('${entry.key} canvas', () async {
        await expectChantGoldenCase(entry.key, width: entry.value);
      });
      test('${entry.key} svg', () async {
        await expectChantSvgGoldenCase(entry.key, width: entry.value);
      });
      test('${entry.key} tree', () async {
        await expectChantSvgTreeGoldenCase(entry.key, width: entry.value);
      });
    }
    test('kyrie svg lines', () async {
      await expectChantSvgLinesGoldenCase('kyrie');
    });
  });
}
