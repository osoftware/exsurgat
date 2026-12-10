import 'dart:ui';

import 'package:exsurgat/exsurgat.dart';
import 'package:flutter_test/flutter_test.dart';

import 'golden_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const cases = <String, double>{
    'drop_cap_variants': 600,
    'drop_cap_special_char': 600,
    'drop_cap_single_letter': 600,
    'two_line_staff': 600,
    'three_line_staff': 600,
    'five_line_staff': 600,
    'english': 600,
    'spanish': 600,
    'note_id_prefix': 600,
    'no_auto_color': 600,
    'no_extra_text_only': 300,
    'extra_text_only_from_first': 300,
    'special_character_settings': 600,
    'no_drop_cap': 600,
    'extra_text_only_narrow': 160,
    'line_break_edge_cases_170': 170,
    'line_break_edge_cases_230': 230,
    'line_break_edge_cases_290': 290,
    'line_break_edge_cases_350': 350,
    'text_only_at_end': 400,
    'narrow': 180,
    'wide': 1400,
    'unlimited_width': 0,
    'staff_height': 600,
    'glyph_multiplier': 600,
    'scale_uses': 600,
    'staff_lines_end_at_last_notation': 900,
    'font_family_attributes': 600,
    'annotation_with_drop_cap': 600,
    'annotations_with_drop_cap': 600,
    'tall_annotations_with_drop_cap': 600,
    'annotation_merged_into_text_left': 600,
    'annotation_not_merged': 600,
    'annotation_spans_mapped': 600,
    'titles': 600,
    'titles_aligned_and_wrapped': 260,
    'colors': 600,
    'spacing_settings': 600,
    'last_line_minimums': 420,
    'text_styles': 600,
    'relayout': 300,
    'edited': 600,
  };

  void configureContext(String name, ChantContext context) {
    if (name.startsWith('line_break_edge_cases_')) {
      context.updateHyphenWidth();
      context.minLyricWordSpacing = context.hyphenWidth / 3;
    }
    switch (name) {
      case 'note_id_prefix':
        context.noteIdPrefix = 'n';
      case 'no_auto_color':
        context.autoColor = false;
      case 'no_extra_text_only':
        context.useExtraTextOnly = false;
      case 'extra_text_only_from_first':
        context.startExtraTextOnlyFromFirst = true;
      case 'special_character_settings':
        context.textBeforeSpecialChar = '(';
        context.textAfterSpecialChar = ')';
        context.specialCharMap['℣'] = 'V';
        context.asteriskProperties['fill'] = const Color(0xff00aa00);
        context.plusProperties['font-weight'] = FontWeight.bold;
      case 'scale_uses':
        context.setScaleDefs(false);
      case 'font_family_attributes':
        context.setFontFamilyAttributes = true;
      case 'annotation_not_merged':
        context.setMergeAnnotationWithTextLeft(false);
      case 'annotation_spans_mapped':
        context.mergeAnnotationWithTextLeft = (groups) => [
          for (final group in groups)
            for (final span in group) span.clone()..text = '[${span.text}]',
        ];
      case 'titles_aligned_and_wrapped':
        context.textStyles['supertitle']!['alignment'] = 'left';
        context.textStyles['title']!['alignment'] = 'right';
        context.textStyles['subtitle']!['alignment'] = 'center';
        context.textStyles['title']!['padding'] = 2.0;
        context.textStyles['leftRight']!['padding'] = 0.5;
      case 'spacing_settings':
        context.interSyllabicMultiplier = 3;
        context.interVerbalMultiplier = 2;
        context.accidentalSpaceMultiplier = 3;
        context.condensingTolerance = 0.1;
        context.maxExtraSpaceInStaffIntervals = 1;
        context.updateHyphenWidth();
        context.minLyricWordSpacing = context.hyphenWidth * 1.5;
      case 'last_line_minimums':
        context.minSyllablesLastLine = 4;
        context.minNotesLastLine = 6;
      case 'text_styles':
        context.textStyles['lyric']!['prefix'] = '<b>';
        context.textStyles['translation']!['prefix'] = '<sc>';
    }
  }

  void configureDocument(String name, ChantDocument document) {
    switch (name) {
      case 'two_line_staff':
        document.score.staffLineCount = 2;
      case 'three_line_staff':
        document.score.staffLineCount = 3;
      case 'five_line_staff':
        document.score.staffLineCount = 5;
      case 'staff_height':
        document.theme = document.theme.copyWith(glyphSize: 90 / 600);
      case 'tall_annotations_with_drop_cap':
        document.theme = document.theme.copyWith(glyphSize: 30 / 600);
      case 'glyph_multiplier':
        document.theme = document.theme.copyWith(
          glyphSize: 37.5 / 600,
          glyphMultiplier: 0.8,
        );
      case 'staff_lines_end_at_last_notation':
        document.score.extendLastSystemStaffLines = false;
      case 'colors':
        document.theme = document.theme.copyWith(
          rubricColor: const Color(0xffaa0000),
          neumeColor: const Color(0xff111111),
          staffLineColor: const Color(0xff222222),
          dividerLineColor: const Color(0xff333333),
          negativeFillColor: const Color(0xffeeeeee),
          textColor: const Color(0xff444444),
        );
      case 'spacing_settings':
        document.theme = document.theme.copyWith(
          minSpaceAboveStaff: 3,
          minSpaceBelowStaff: 2,
          spaceBetweenSystems: 2.5,
          minLedgerSeparation: 3,
        );
      case 'text_styles':
        document.theme = document.theme.copyWith(
          aboveLine: TextStyleDefinition(
            size: FontSize.absolute(const Scalar(20)),
          ),
          translation: TextStyleDefinition(color: const Color(0xff006600)),
        );
    }
  }

  void afterLayout(String name, ChantDocument document) {
    if (name == 'relayout') {
      for (final width in [800.0, 450.0]) {
        document.score
          ..performLayout(document.ctxt)
          ..layoutChantLines(document.ctxt, width);
      }
    } else if (name == 'edited') {
      final original = document.source;
      final firstEdit = original
          .replaceFirst('KY(f)', 'KY(fg)')
          .replaceFirst('son.(f.) (::)', 'son.(f.) (:)');
      final secondEdit = original
          .replaceFirst('(c4)', '(c3)')
          .replaceFirst('Chri(e!fgf)', 'Chri(e!fgf_)ste(e.) (,) Chri(e)');
      for (final edit in [firstEdit, secondEdit]) {
        document.updateSource(edit);
        document.score
          ..performLayout(document.ctxt)
          ..layoutChantLines(document.ctxt, 600);
      }
    }
  }

  group('Rendering settings goldens', () {
    for (final entry in cases.entries) {
      void configure(ChantContext context) =>
          configureContext(entry.key, context);
      void prepare(ChantDocument document) =>
          configureDocument(entry.key, document);
      void finish(ChantDocument document) => afterLayout(entry.key, document);
      test('${entry.key} canvas', () async {
        await expectChantGoldenCase(
          entry.key,
          width: entry.value,
          configureContext: configure,
          configureDocument: prepare,
          afterLayout: finish,
        );
      });
      test('${entry.key} svg', () async {
        await expectChantSvgGoldenCase(
          entry.key,
          width: entry.value,
          configureContext: configure,
          configureDocument: prepare,
          afterLayout: finish,
        );
      });
      test('${entry.key} tree', () async {
        await expectChantSvgTreeGoldenCase(
          entry.key,
          width: entry.value,
          configureContext: configure,
          configureDocument: prepare,
          afterLayout: finish,
        );
      });
    }
    test('titles svg lines', () async {
      await expectChantSvgLinesGoldenCase('titles');
    });
    test('two_line_staff svg lines', () async {
      await expectChantSvgLinesGoldenCase(
        'two_line_staff',
        configureDocument: (document) => document.score.staffLineCount = 2,
      );
    });
    test('tree_zoom tree', () async {
      await expectChantSvgTreeGoldenCase('tree_zoom', zoom: 1.5);
    });
    test('tree_zoom canvas', () async {
      await expectChantGoldenCase('tree_zoom', scale: 1.5);
    });
  });
}
