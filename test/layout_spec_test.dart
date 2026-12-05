import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/layout_spec.dart';

void main() {
  test('2x2 网格生成 4 个槽位且不越界', () {
    final slots = LayoutSpec.grid(2, 2, gap: 0.02);
    expect(slots.length, 4);
    for (final s in slots) {
      expect(s.rect.right, lessThanOrEqualTo(1.0 + 1e-9));
      expect(s.rect.bottom, lessThanOrEqualTo(1.0 + 1e-9));
    }
  });
}
