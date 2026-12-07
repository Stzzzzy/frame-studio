import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/layout_spec.dart';
import 'package:frame_studio/core/renderer.dart';
import 'package:frame_studio/core/shot_info.dart';

Future<ui.Image> _solid(int w, int h) {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = const Color(0xFF336699));
  return rec.endRecording().toImage(w, h);
}

void main() {
  // 胶片照片没有 EXIF，只套用了胶卷预设：每种印框都应该有文字区域并能正常渲染。
  const filmOnly = ShotInfo(film: 'Kodak Portra 400', iso: '400');

  test('只有胶卷信息时 hasText 为真，文字为胶卷名', () {
    expect(filmOnly.toCaption(), 'Kodak Portra 400');
    for (final f in [FrameStyle.exifBar, FrameStyle.polaroid, FrameStyle.even, FrameStyle.blurCard]) {
      final spec = LayoutSpec(aspect: 1, slots: LayoutSpec.grid(1, 1), frame: f, info: filmOnly);
      expect(spec.hasText, isTrue, reason: '$f');
    }
    // 无框也能印参数（下方留白或叠在照片上）
    expect(const LayoutSpec(aspect: 1, slots: [], frame: FrameStyle.none, info: filmOnly).hasText, isTrue);
    expect(const LayoutSpec(aspect: 1, slots: [], frame: FrameStyle.none).hasText, isFalse);
  });

  test('模糊度 0 到 100% 都能渲染（模糊卡片、完整 + 模糊背景）', () async {
    final img = await _solid(300, 200);
    for (final b in [0.0, 0.5, 1.0]) {
      for (final spec in [
        LayoutSpec(aspect: 1, slots: const [Slot(rect: Rect.fromLTWH(0, 0, 1, 1), imagePath: 'a')], frame: FrameStyle.blurCard, blurStrength: b),
        LayoutSpec(aspect: 1, slots: const [Slot(rect: Rect.fromLTWH(0, 0, 1, 1), imagePath: 'a')], fitMode: FitMode.fill, background: FillBackground.blur, blurStrength: b),
      ]) {
        final out = await renderLayout(spec, {'a': img}, 200);
        expect(out.width, 200, reason: 'blur=$b');
      }
    }
  });

  test('各种印框 + 文字位置 + 裁切位置都能渲染', () async {
    final img = await _solid(300, 200);
    for (final f in FrameStyle.values) {
      for (final a in [null, ...CaptionAlign.values]) {
        final spec = LayoutSpec(
          aspect: 3 / 4,
          slots: [Slot(rect: const Rect.fromLTWH(0, 0, 1, 1), imagePath: 'a', focus: const Offset(0.5, -1))],
          frame: f,
          fitMode: FitMode.crop,
          info: filmOnly,
          textScale: 1.5,
          captionAlign: a,
        );
        final out = await renderLayout(spec, {'a': img}, 300);
        expect(out.width, 300);
      }
    }
  });

  test('文字放大后参数栏变高', () {
    LayoutSpec spec(double s) =>
        LayoutSpec(aspect: 1, slots: LayoutSpec.grid(1, 1), frame: FrameStyle.exifBar, info: filmOnly, textScale: s);
    final small = contentRect(const Size(1000, 1000), spec(1));
    final big = contentRect(const Size(1000, 1000), spec(2));
    expect(big.height, lessThan(small.height));
  });

  test('有品牌 Logo 图片和胶卷品牌时能渲染', () async {
    final img = await _solid(300, 200);
    final logo = await _solid(120, 40);
    const info = ShotInfo(camera: 'SONY ILCE-7CM2', lens: 'FE 35mm F1.8', film: 'Kodak Portra 400', date: '2026.12.05');
    for (final f in [FrameStyle.exifBar, FrameStyle.polaroid]) {
      final spec = LayoutSpec(
        aspect: 1,
        slots: [Slot(rect: const Rect.fromLTWH(0, 0, 1, 1), imagePath: 'a')],
        frame: f,
        info: info,
      );
      final out = await renderLayout(spec, {'a': img, 'logo:sony': logo, 'logo:film:kodak': logo}, 400);
      expect(out.width, 400);
    }
  });

  test('印框 + 平台比例（完整放进）：照片保持原比例居中，四周只有一层边', () async {
    final img = await _solid(300, 200);
    for (final f in [FrameStyle.even, FrameStyle.polaroid, FrameStyle.exifBar, FrameStyle.none]) {
      final spec = LayoutSpec(
        aspect: 9 / 16,
        contentAspect: 1.5,
        slots: [Slot(rect: const Rect.fromLTWH(0, 0, 1, 1), imagePath: 'a')],
        frame: f,
        fitMode: FitMode.fill,
        background: FillBackground.blur,
        info: filmOnly,
      );
      final r = contentRect(const Size(900, 1600), spec);
      expect(r.width / r.height, closeTo(1.5, 1e-6), reason: '$f');
      expect(r.center.dx, closeTo(450, 1e-6));
      final out = await renderLayout(spec, {'a': img}, 300);
      expect(out.height, (300 * 16 / 9).round());
    }
  });

  test('无框时参数可以放下方或叠在照片上', () async {
    final img = await _solid(300, 200);
    for (final place in CaptionPlace.values) {
      final spec = LayoutSpec(
        aspect: 1,
        slots: [Slot(rect: const Rect.fromLTWH(0, 0, 1, 1), imagePath: 'a')],
        frame: FrameStyle.none,
        info: const ShotInfo(camera: 'Hasselblad 503CW', lens: 'Planar 80mm', film: 'Kodak Vision3 500T 5219'),
        captionPlace: place,
        textFont: 'Manrope',
        textColor: const Color(0xFFF08A24),
      );
      final r = contentRect(const Size(1000, 1000), spec);
      if (place == CaptionPlace.below) {
        expect(r.height, lessThan(1000));
      } else {
        expect(r.height, 1000);
      }
      expect((await renderLayout(spec, {'a': img}, 300)).width, 300);
    }
  });

  test('拍摄参数可以自定义分行；行数多时文字带变高', () async {
    final img = await _solid(300, 200);
    const info = ShotInfo(camera: 'SONY ILCE-7CM2', lens: 'FE 35mm F1.8', aperture: '8', shutter: '1/125', iso: '100', date: '2026.12.05');
    LayoutSpec spec(List<List<String>> lines, CaptionAlign a) => LayoutSpec(
          aspect: 1,
          slots: [Slot(rect: const Rect.fromLTWH(0, 0, 1, 1), imagePath: 'a')],
          frame: FrameStyle.polaroid,
          info: info,
          fields: {for (final l in lines) ...l},
          captionLines: lines,
          captionAlign: a,
        );
    final two = spec([['camera', 'lens'], ['aperture', 'shutter', 'iso', 'date']], CaptionAlign.center);
    final four = spec(ShotInfo.defaultLines, CaptionAlign.center);
    expect(contentRect(const Size(1000, 1000), four).height, lessThan(contentRect(const Size(1000, 1000), two).height));
    for (final a in CaptionAlign.values) {
      for (final lines in [ShotInfo.defaultLines, [['date', 'camera'], ['iso', 'lens', 'aperture']], [['lens']]]) {
        expect((await renderLayout(spec(lines, a), {'a': img}, 300)).width, 300);
      }
    }
  });

  test('格子里放大照片：导出宽度不会因为放大而凭空变大', () async {
    final img = await _solid(3000, 2000);
    LayoutSpec spec(double z) => LayoutSpec(
          aspect: 1,
          slots: [Slot(rect: const Rect.fromLTWH(0, 0, 1, 1), imagePath: 'a', scale: z, focus: const Offset(1, 0))],
          fitMode: FitMode.crop,
        );
    final w1 = nativeExportWidth(spec(1), {'a': img});
    final w3 = nativeExportWidth(spec(3), {'a': img});
    expect(w3, lessThanOrEqualTo(w1));
    expect((await renderLayout(spec(3), {'a': img}, 200)).width, 200);
  });
}
