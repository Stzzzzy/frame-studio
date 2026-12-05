import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'layout_spec.dart';

/// 按 LayoutSpec 把照片画到 [size] 大小的画布上。
/// 预览（小尺寸）和导出（原分辨率）共用这一个函数。
void paintLayout(
  Canvas canvas,
  Size size,
  LayoutSpec spec,
  Map<String, ui.Image> images,
) {
  final short = size.shortestSide;
  canvas.drawRect(Offset.zero & size, Paint()..color = spec.backgroundColor);

  // 印框留出的内容区域。
  final fw = spec.frame == FrameStyle.none ? 0.0 : spec.frameWidth * short;
  final bottomExtra = switch (spec.frame) {
    FrameStyle.polaroid => fw * 3,
    FrameStyle.exifBar => fw * 2.5,
    _ => 0.0,
  };
  final content = Rect.fromLTRB(fw, fw, size.width - fw, size.height - fw - bottomExtra);

  for (final slot in spec.slots) {
    final r = Rect.fromLTWH(
      content.left + slot.rect.left * content.width,
      content.top + slot.rect.top * content.height,
      slot.rect.width * content.width,
      slot.rect.height * content.height,
    );
    final img = slot.imagePath == null ? null : images[slot.imagePath];
    if (img == null) {
      canvas.drawRect(r, Paint()..color = const Color(0xFFE0E0E0));
      continue;
    }
    _paintImage(canvas, r, img, spec, slot);
  }

  if ((spec.frame == FrameStyle.exifBar || spec.frame == FrameStyle.polaroid) &&
      (spec.caption?.isNotEmpty ?? false)) {
    final tp = TextPainter(
      text: TextSpan(
        text: spec.caption,
        style: TextStyle(color: const Color(0xFF222222), fontSize: fw * 0.75, height: 1.3),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: content.width);
    tp.paint(canvas, Offset(content.left, content.bottom + (fw + bottomExtra - tp.height) / 2));
  }
}

void _paintImage(Canvas canvas, Rect r, ui.Image img, LayoutSpec spec, Slot slot) {
  final src = Size(img.width.toDouble(), img.height.toDouble());
  final fit = spec.fitMode == FitMode.crop ? BoxFit.cover : BoxFit.contain;
  final fitted = applyBoxFit(fit, src, r.size);
  final srcRect = Alignment.center.inscribe(fitted.source, Offset.zero & src);
  final dst = Alignment.center
      .inscribe(fitted.destination * slot.scale, r)
      .shift(slot.offset);

  canvas.save();
  canvas.clipRect(r);
  if (spec.fitMode == FitMode.fill && spec.background == FillBackground.blur) {
    // 模糊原图作为填充背景。
    final cover = applyBoxFit(BoxFit.cover, src, r.size);
    canvas.drawImageRect(
      img,
      Alignment.center.inscribe(cover.source, Offset.zero & src),
      r,
      Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: r.shortestSide / 20, sigmaY: r.shortestSide / 20),
    );
  }
  canvas.drawImageRect(img, srcRect, dst, Paint()..filterQuality = FilterQuality.high);
  canvas.restore();
}

/// 离屏渲染成品，[width] 为导出宽度（像素）。
Future<ui.Image> renderLayout(LayoutSpec spec, Map<String, ui.Image> images, int width) {
  final height = (width * spec.aspectHeight / spec.aspectWidth).round();
  final recorder = ui.PictureRecorder();
  paintLayout(Canvas(recorder), Size(width.toDouble(), height.toDouble()), spec, images);
  return recorder.endRecording().toImage(width, height);
}
