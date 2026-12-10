import 'package:exsurgat/exsurgat.dart';
import 'package:exsurgat/src/elements/visualizers/curly_brace_visualizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('accented curly braces create and position their accent', () {
    final context = ChantContext();
    final brace = CurlyBraceVisualizer(context, 10, 30, 0, true, true);

    expect(brace.accent, isNotNull);
    expect(brace.accent!.bounds.x, 20);
    expect(brace.accent!.bounds.height, greaterThan(0));
    expect(
      brace.accent!.bounds.y,
      lessThan(brace.bounds.y - context.staffInterval / 4),
    );
    expect(brace.createSvgNode(context).getAttribute('class'), 'accentedBrace');
  });
}
