import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/collage_templates.dart';
import 'package:frame_studio/core/aspect_ratios.dart';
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

  test('推荐组合的模板和比例都存在；4 张 XPan 放进 9:16 时宽度占满', () {
    for (final r in collageRecipes) {
      expect(() => r.template, returnsNormally);
      expect(aspectPresets.where((a) => a.group == r.aspectGroup && a.label == r.aspectLabel), hasLength(1));
    }
    final four = collageTemplates.firstWhere((t) => t.label == '四张 XPan 纵向');
    expect(four.aspect, greaterThan(9 / 16)); // 比画布宽 → 宽度占满
    expect(const CollageTemplate('5', 1, 5, 65, 24).aspect, lessThan(9 / 16)); // 5 条放不下
  });

  test('切图区域：缩小并移到右边', () {
    final r = cropRectFor(const Size(6000, 2000), 1, const Offset(1, 0), 0.5);
    expect(r.width, 1000);
    expect(r.right, 6000);
  });

  test('纯拼接：上下拼时整体比例 = 1 / 各张高度之和', () {
    final l = stackLayout([1.5, 0.75], vertical: true);
    expect(l.aspect, closeTo(0.5, 1e-9));
    expect(l.rects[0].height, closeTo(1 / 3, 1e-9));
    final h = stackLayout([1.5, 0.75], vertical: false);
    expect(h.aspect, closeTo(2.25, 1e-9));
  });
}
