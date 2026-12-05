import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'layout_spec.dart';

/// 印框尺寸（像素）。
({double side, double bottom}) _frameMetrics(Size size, LayoutSpec spec) {
  final fw = spec.frame == FrameStyle.none ? 0.0 : spec.frameWidth * size.shortestSide;
  final bottom = switch (spec.frame) {
    FrameStyle.polaroid => fw * 3,
    FrameStyle.exifBar => fw * 2.5,
    _ => 0.0,
  };
  return (side: fw, bottom: bottom);
}

/// 印框内放照片的区域。
Rect contentRect(Size size, LayoutSpec spec) {
  final f = _frameMetrics(size, spec);
  var content = Rect.fromLTRB(f.side, f.side, size.width - f.side, size.height - f.side - f.bottom);
  final ca = spec.contentAspect;
  if (ca != null && content.width > 0 && content.height > 0) {
    final s = content.width / content.height > ca
        ? Size(content.height * ca, content.height)
        : Size(content.width, content.width / ca);
    content = Alignment.center.inscribe(s, content);
  }
  return content;
}

/// 每个槽位在画布上的像素位置。
List<Rect> slotRects(Size size, LayoutSpec spec) {
  final c = contentRect(size, spec);
  return [
    for (final s in spec.slots)
      Rect.fromLTWH(
        c.left + s.rect.left * c.width,
        c.top + s.rect.top * c.height,
        s.rect.width * c.width,
        s.rect.height * c.height,
      ),
  ];
}

/// “原比例”时的画布比例：让印框内区域恰好等于 contentAspect，不留多余空白。
double canvasAspectForContent(LayoutSpec spec) {
  final target = spec.contentAspect ?? spec.aspect;
  var a = target;
  for (var i = 0; i < 20; i++) {
    final size = Size(1000, 1000 / a);
    final f = _frameMetrics(size, spec);
    final innerW = size.width - 2 * f.side, innerH = size.height - 2 * f.side - f.bottom;
    // 已知内部比例 target，反推画布高度。
    final h = innerW / target + 2 * f.side + f.bottom;
    a = size.width / h;
    if ((innerW / innerH - target).abs() < 1e-6) break;
  }
  return a;
}

/// 不损失分辨率的导出宽度：让每张照片都以不低于 1:1 的像素比例画到画布上。
/// [maxSide] 防止超出 GPU 纹理上限。
int nativeExportWidth(LayoutSpec spec, Map<String, ui.Image> images, {int maxSide = 16384}) {
  const w0 = 1000.0;
  final size = Size(w0, w0 / spec.aspect);
  final rects = slotRects(size, spec);
  var scale = 1.0;
  for (var i = 0; i < spec.slots.length; i++) {
    final img = images[spec.slots[i].imagePath];
    if (img == null) continue;
    final src = Size(img.width.toDouble(), img.height.toDouble());
    final fitted = applyBoxFit(spec.fitMode == FitMode.crop ? BoxFit.cover : BoxFit.contain, src, rects[i].size);
    final dstW = fitted.destination.width * spec.slots[i].scale;
    if (dstW > 0) scale = math.max(scale, fitted.source.width / dstW);
  }
  var width = w0 * scale;
  final height = width / spec.aspect;
  final longest = math.max(width, height);
  if (longest > maxSide) width *= maxSide / longest;
  return math.max(1, width.ceil());
}

/// 按 LayoutSpec 把照片画到 [size] 大小的画布上。
/// 预览（小尺寸）和导出（原分辨率）共用这一个函数。
void paintLayout(
  Canvas canvas,
  Size size,
  LayoutSpec spec,
  Map<String, ui.Image> images,
) {
  canvas.drawRect(Offset.zero & size, Paint()..color = spec.backgroundColor);
  final rects = slotRects(size, spec);
  for (var i = 0; i < spec.slots.length; i++) {
    final slot = spec.slots[i];
    final img = slot.imagePath == null ? null : images[slot.imagePath];
    if (img == null) {
      canvas.drawRect(rects[i], Paint()..color = const Color(0xFFE0E0E0));
      continue;
    }
    _paintImage(canvas, rects[i], img, spec, slot);
  }

  final f = _frameMetrics(size, spec);
  if ((spec.frame == FrameStyle.exifBar || spec.frame == FrameStyle.polaroid) &&
      (spec.caption?.isNotEmpty ?? false)) {
    final content = contentRect(size, spec);
    final tp = TextPainter(
      text: TextSpan(
        text: spec.caption,
        style: TextStyle(color: const Color(0xFF222222), fontSize: f.side * 0.75, height: 1.3),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: content.width);
    final barTop = size.height - f.side - f.bottom;
    tp.paint(canvas, Offset(content.left, barTop + (f.side + f.bottom - tp.height) / 2));
  }
}

void _paintImage(Canvas canvas, Rect r, ui.Image img, LayoutSpec spec, Slot slot) {
  final src = Size(img.width.toDouble(), img.height.toDouble());
  final fit = spec.fitMode == FitMode.crop ? BoxFit.cover : BoxFit.contain;
  final fitted = applyBoxFit(fit, src, r.size);
  final srcRect = Alignment.center.inscribe(fitted.source, Offset.zero & src);
  final dst = Alignment.center.inscribe(fitted.destination * slot.scale, r).shift(slot.offset);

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

/// 离屏渲染成品。[width] 为空时按原图像素计算（不损失分辨率）。
Future<ui.Image> renderLayout(LayoutSpec spec, Map<String, ui.Image> images, [int? width]) {
  final w = width ?? nativeExportWidth(spec, images);
  final h = (w / spec.aspect).round();
  final recorder = ui.PictureRecorder();
  paintLayout(Canvas(recorder), Size(w.toDouble(), h.toDouble()), spec, images);
  return recorder.endRecording().toImage(w, h);
}
