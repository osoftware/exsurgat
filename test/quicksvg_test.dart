import 'package:exsurgat/src/quick_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('QuickSvg', () {
    test('creates svg and element nodes using xml nodes', () {
      final svg = QuickSvg.svg('100', '200');
      expect(svg.name.local, 'svg');
      expect(svg.getAttribute('width'), '100');
      expect(svg.getAttribute('height'), '200');
      expect(svg.getAttribute('xmlns'), QuickSvg.ns);
      final xlinkDeclaration = svg.getAttributeNode('xmlns:xlink')!;
      expect(xlinkDeclaration.name.prefix, 'xmlns');
      expect(xlinkDeclaration.name.namespaceUri, QuickSvg.xmlns);

      final rect = QuickSvg.createNode('rect', {
        'x': '1',
        'y': '2',
        'fill': '#000',
      });
      expect(rect.name.local, 'rect');
      expect(rect.getAttribute('x'), '1');
      expect(rect.getAttribute('y'), '2');
      expect(rect.getAttribute('fill'), '#000');
    });

    test('preserves namespace declaration prefix and namespace URI', () {
      final svg = QuickSvg.createNode('svg', {
        'xmlns:xlink': QuickSvg.xlink,
      });

      final declaration = svg.getAttributeNode('xmlns:xlink')!;
      expect(declaration.name.prefix, 'xmlns');
      expect(declaration.name.namespaceUri, 'http://www.w3.org/2000/xmlns/');
      expect(
        svg.getAttribute('xlink', namespaceUri: QuickSvg.xmlns),
        QuickSvg.xlink,
      );
    });

    test('builds a lightweight svg tree descriptor', () {
      final tree = QuickSvg.createSvgTree('g', {
        'class': 'note',
      }, QuickSvg.createNode('rect', {'x': '1'}));
      expect(tree.name, 'g');
      expect(tree.props['class'], 'note');
      expect(tree.children, hasLength(1));
    });
  });
}
