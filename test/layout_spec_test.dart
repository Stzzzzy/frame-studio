import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/aspect_ratios.dart';
import 'package:frame_studio/core/layout_spec.dart';
import 'package:frame_studio/core/renderer.dart';

void main() {
  test('2x2 网格生成 4 个槽位且不越界', () {
    final slots = LayoutSpec.grid(2, 2, gap: 0.02);
    expect(slots.length, 4);
    for (final s in slots) {
      expect(s.rect.right, lessThanOrEqualTo(1.0 + 1e-9));
      expect(s.rect.bottom, lessThanOrEqualTo(1.0 + 1e-9));
    }
  });

  test('原比例 + 拍立得框：印框内区域恰好等于内容比例', () {
    final spec = LayoutSpec(
      aspect: 1,
      contentAspect: 3 / 2,
      slots: LayoutSpec.grid(1, 1),
      frame: FrameStyle.polaroid,
    );
    final a = canvasAspectForContent(spec);
    final fixed = LayoutSpec(aspect: a, contentAspect: null, slots: spec.slots, frame: FrameStyle.polaroid);
    final c = contentRect(Size(3000, 3000 / a), fixed);
    expect(c.width / c.height, closeTo(3 / 2, 1e-3));
  });

  test('每个平台分组都有预设', () {
    for (final g in ['通用', 'Instagram', '微信', '小红书']) {
      expect(aspectPresets.where((p) => p.group == g), isNotEmpty);
    }
  });
}
