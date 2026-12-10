import 'dart:convert';
import 'dart:io';

import 'package:exsurgat/exsurgat.dart';
import 'package:exsurgat/src/quick_svg.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads and renders a case stored under `test/golden/cases/<name>/`.
Future<void> expectChantGoldenCase(
  String name, {
  double width = 600,
  double scale = 1,
  void Function(ChantContext)? configureContext,
  void Function(ChantDocument)? configureDocument,
  void Function(ChantDocument)? afterLayout,
}) async {
  final gabc = await File('test/golden/cases/$name/source.gabc').readAsString();
  await expectChantGolden(
    gabc,
    golden: 'cases/$name/rendered.png',
    width: width,
    scale: scale,
    configureContext: configureContext,
    configureDocument: configureDocument,
    afterLayout: afterLayout,
  );
}

/// Compares the structured SVG tree, excluding interactive source references.
Future<void> expectChantSvgTreeGoldenCase(
  String name, {
  double width = 600,
  void Function(ChantContext)? configureContext,
  void Function(ChantDocument)? configureDocument,
  void Function(ChantDocument)? afterLayout,
  double? zoom,
}) async {
  final directory = Uri.directory('test/golden/cases/$name/');
  final source = await File.fromUri(directory.resolve('source.gabc'))
      .readAsString();
  final context = ChantContext(textMeasuringStrategy: .svg);
  configureContext?.call(context);
  final document = ChantDocument.fromSource(source, context);
  try {
    configureDocument?.call(document);
    final score = document.score;
    score
      ..performLayout(context)
      ..layoutChantLines(context, width);
    afterLayout?.call(document);
    final result = const JsonEncoder.withIndent('  ')
        .convert(_serializeTree(score.createSvgTree(context, zoom)));
    final golden = File.fromUri(directory.resolve('tree.json'));
    if (autoUpdateGoldenFiles) {
      await golden.writeAsString(result);
    } else {
      expect(result, await golden.readAsString(), reason: '$name SVG tree');
    }
  } finally {
    document.score.disposePictureCaches();
    document.dispose();
  }
}

/// Compares the separate SVG documents generated for each chant line.
Future<void> expectChantSvgLinesGoldenCase(
  String name, {
  double width = 600,
  void Function(ChantDocument)? configureDocument,
}) async {
  final directory = Uri.directory('test/golden/cases/$name/');
  final source = await File.fromUri(directory.resolve('source.gabc'))
      .readAsString();
  final context = ChantContext(textMeasuringStrategy: .svg);
  final document = ChantDocument.fromSource(source, context);
  try {
    configureDocument?.call(document);
    final score = document.score;
    score
      ..performLayout(context)
      ..layoutChantLines(context, width);
    final result = score
        .createSvgNodeForEachLine(context)
        .map((line) => line.toXmlString(pretty: true, indent: '  '))
        .join('\n');
    final golden = File.fromUri(directory.resolve('lines.svg'));
    if (autoUpdateGoldenFiles) {
      await golden.writeAsString(result);
    } else {
      expect(result, await golden.readAsString(), reason: '$name SVG lines');
    }
  } finally {
    document.score.disposePictureCaches();
    document.dispose();
  }
}

Object? _serializeTree(Object? value) {
  if (value is SvgTreeNode) {
    return {
      'name': value.name,
      'props': _serializeTree(value.props),
      'children': value.children.map(_serializeTree).toList(),
    };
  }
  if (value is Map) {
    return {
      for (final entry in value.entries)
        if (entry.key != 'dataSource' && entry.key != 'source')
          entry.key.toString(): _serializeTree(entry.value),
    };
  }
  if (value is Iterable) return value.map(_serializeTree).toList();
  if (value == null || value is num || value is String || value is bool) {
    return value;
  }
  return value.toString();
}

/// Compares SVG output with a separately measured SVG baseline.
Future<void> expectChantSvgGoldenCase(
  String name, {
  double width = 600,
  void Function(ChantContext)? configureContext,
  void Function(ChantDocument)? configureDocument,
  void Function(ChantDocument)? afterLayout,
}) async {
  final directory = Uri.directory('test/golden/cases/$name/');
  final source = await File.fromUri(directory.resolve('source.gabc'))
      .readAsString();
  final context = ChantContext(textMeasuringStrategy: .svg);
  configureContext?.call(context);
  final document = ChantDocument.fromSource(source, context);
  try {
    configureDocument?.call(document);
    final score = document.score;
    score
      ..performLayout(document.ctxt)
      ..layoutChantLines(document.ctxt, width);
    afterLayout?.call(document);
    final result = score
        .createSvgNode(document.ctxt)
        .toXmlString(pretty: true, indent: '  ');
    final golden = File.fromUri(directory.resolve('rendered.svg'));
    if (autoUpdateGoldenFiles) {
      await golden.writeAsString(result);
    } else {
      expect(result, await golden.readAsString(), reason: '$name SVG');
    }
  } finally {
    document.score.disposePictureCaches();
    document.dispose();
  }
}

/// Renders a GABC body on the Flutter canvas and compares it with a golden.
///
/// The test binding's Ahem font makes text measurements reproducible. Each
/// case gets a fresh document; use GABC headers to configure its theme.
Future<void> expectChantGolden(
  String gabc, {
  required String golden,
  double width = 600,
  double scale = 1,
  void Function(ChantContext)? configureContext,
  void Function(ChantDocument)? configureDocument,
  void Function(ChantDocument)? afterLayout,
}) async {
  final context = ChantContext();
  configureContext?.call(context);
  final document = ChantDocument.fromSource(gabc, context);
  final score = document.score;
  try {
    configureDocument?.call(document);
    score
      ..performLayout(context)
      ..layoutChantLines(context, width);
    afterLayout?.call(document);
    final image = await score.createImage(context, scale: scale);
    try {
      await expectLater(image, matchesGoldenFile(golden));
    } finally {
      image.dispose();
    }
  } finally {
    score.disposePictureCaches();
    document.dispose();
  }
}
