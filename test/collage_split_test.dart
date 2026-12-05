import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/collage_templates.dart';
import 'package:frame_studio/core/split.dart';

void main() {
  test('三张 XPan 纵向：整体 65:72，每格保持 65:24', () {
    final t = collageTemplates.firstWhere((t) => t.label == '三张 XPan 纵向');
    expect(t.aspect, closeTo(65 / 72, 1e-9));
    final a = t.aspectWithGap(0.02);
    for (final s in t.slots(gap: 0.02)) {
      // 槽位是归一化坐标，换算回真实比例。
      expect(s.rect.width / s.rect.height * a, closeTo(65 / 24, 1e-6));
    }
  });

  test('全景图切 3×3：裁成正方形区域', () {
    final r = cropRectFor(const Size(6000, 2000), 1);
    expect(r.width, 2000);
    expect(r.height, 2000);
    expect(r.left, 2000);
  });
}
