import 'dart:convert';
import 'dart:io';

import 'package:exsurgat/exsurgat.dart';
import 'package:exsurgat/src/glyphs.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> expectTable(String name, Object value) async {
  final file = File.fromUri(
    Uri.directory('test/golden/tables/').resolve('$name.json'),
  );
  final result = const JsonEncoder.withIndent('  ').convert(value);
  if (autoUpdateGoldenFiles) {
    await file.parent.create(recursive: true);
    await file.writeAsString(result);
  } else {
    expect(result, await file.readAsString(), reason: '$name table');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('glyph definitions', () async {
    await expectTable('glyphs', {
      for (final entry in glyphs.entries)
        entry.key.code: {
          'align': entry.value.align,
          'bounds': {
            'x': entry.value.bounds.x,
            'y': entry.value.bounds.y,
            'width': entry.value.bounds.width,
            'height': entry.value.bounds.height,
          },
          'origin': {'x': entry.value.origin.x, 'y': entry.value.origin.y},
          'paths': [
            for (final path in entry.value.paths)
              {'type': path.type, 'data': path.data},
          ],
        },
    });
  });

  test('greextra glyphs', () async {
    await expectTable('greextra_glyphs', greextraGlyphs);
  });

  test('resolved text styles', () async {
    final context = ChantContext(textMeasuringStrategy: .svg);
    await expectTable('text_styles', {
      'css': context.createStyleCss(),
      'styles': {
        for (final entry in context.textStyles.entries)
          entry.key: {
            for (final value in entry.value.entries)
              value.key: switch (value.value) {
                null || num() || String() || bool() => value.value,
                List() =>
                  (value.value as List).map((item) => item.toString()).toList(),
                _ => value.value.toString(),
              },
          },
      },
    });
  });
}
