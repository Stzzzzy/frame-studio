import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'layout_spec.dart';

/// 印框尺寸（像素）。
({double side, double top, double bottom}) _frameMetrics(Size size, LayoutSpec spec) {
  final fw = spec.frameWidth * size.shortestSide;
  return switch (spec.frame) {
    FrameStyle.none => (side: 0.0, top: 0.0, bottom: 0.0),
    FrameStyle.even => (side: fw, top: fw, bottom: fw),
    FrameStyle.polaroid => (side: fw, top: fw, bottom: fw * (spec.hasText ? 3.5 : 3)),
    // 参数栏：左右上不留边，底部一条信息栏。
    FrameStyle.exifBar => (side: 0.0, top: 0.0, bottom: size.shortestSide * 0.1),
    FrameStyle.blurCard => (side: fw * 2, top: fw * 2, bottom: fw * (spec.hasText ? 4.5 : 2)),
  };
}

/// 印框内放照片的区域。
Rect contentRect(Size size, LayoutSpec spec) {
  final f = _frameMetrics(size, spec);
  var content = Rect.fromLTRB(f.side, f.top, size.width - f.side, size.height - f.bottom);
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
    final innerW = size.width - 2 * f.side, innerH = size.height - f.top - f.bottom;
    // 已知内部比例 target，反推画布高度。
    final h = innerW / target + f.top + f.bottom;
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
  final full = Offset.zero & size;
  canvas.drawRect(full, Paint()..color = spec.backgroundColor);

  // 模糊背景卡片：用第一张照片放大模糊铺满画布。
  ui.Image? firstImg;
  for (final s in spec.slots) {
    firstImg ??= images[s.imagePath];
  }
  if (spec.frame == FrameStyle.blurCard && firstImg != null) {
    final src = Size(firstImg.width.toDouble(), firstImg.height.toDouble());
    final cover = applyBoxFit(BoxFit.cover, src, size);
    canvas.save();
    canvas.clipRect(full);
    canvas.drawImageRect(
      firstImg,
      Alignment.center.inscribe(cover.source, Offset.zero & src),
      full.inflate(size.shortestSide * 0.05),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(sigmaX: size.shortestSide / 25, sigmaY: size.shortestSide / 25),
    );
    canvas.drawRect(full, Paint()..color = const Color(0x33000000));
    canvas.restore();
  }

  final rects = slotRects(size, spec);
  final radius = spec.frame == FrameStyle.blurCard ? size.shortestSide * 0.015 : 0.0;
  for (var i = 0; i < spec.slots.length; i++) {
    final slot = spec.slots[i];
    final img = slot.imagePath == null ? null : images[slot.imagePath];
    if (img == null) {
      canvas.drawRect(rects[i], Paint()..color = const Color(0x55888888));
      continue;
    }
    if (spec.frame == FrameStyle.blurCard) {
      // 阴影
      canvas.drawRRect(
        RRect.fromRectAndRadius(rects[i].shift(Offset(0, size.shortestSide * 0.006)), Radius.circular(radius)),
        Paint()
          ..color = const Color(0x88000000)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.shortestSide * 0.012),
      );
    }
    _paintImage(canvas, rects[i], img, spec, slot, radius);
  }

  if (spec.hasText) _paintText(canvas, size, spec);
}

Color _textColorOn(Color bg) => bg.computeLuminance() > 0.5 ? const Color(0xFF1E1E1E) : const Color(0xFFF2F2F2);

TextPainter _tp(String text, double fontSize, Color color, {bool bold = false, TextAlign align = TextAlign.left}) =>
    TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          height: 1.2,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
          letterSpacing: fontSize * 0.02,
        ),
      ),
      textAlign: align,
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    );

void _paintText(Canvas canvas, Size size, LayoutSpec spec) {
  final info = spec.info!;
  final fields = spec.fields;
  final f = _frameMetrics(size, spec);
  final content = contentRect(size, spec);
  final barTop = size.height - f.bottom;

  switch (spec.frame) {
    case FrameStyle.exifBar:
      // 左：机身（粗）/ 镜头；右：参数（粗）/ 胶卷 · 日期；中间竖线分隔。
      final pad = f.bottom * 0.35;
      final big = f.bottom * 0.2, small = f.bottom * 0.15;
      final main = _textColorOn(spec.backgroundColor);
      final sub = main.withValues(alpha: 0.55);
      final half = size.width / 2 - pad * 1.5;
      final camera = _tp(info.value('camera', fields), big, main, bold: true)..layout(maxWidth: half);
      final lens = _tp(info.value('lens', fields), small, sub)..layout(maxWidth: half);
      final params = _tp(info.paramLine(fields), big, main, bold: true)..layout(maxWidth: half);
      final filmDate = _tp(info.filmDateLine(fields), small, sub)..layout(maxWidth: half);

      double blockY(TextPainter a, TextPainter b) =>
          barTop + (f.bottom - a.height - (b.plainText.isEmpty ? 0 : b.height + small * 0.3)) / 2;
      final ly = blockY(camera, lens);
      camera.paint(canvas, Offset(pad, ly));
      if (lens.plainText.isNotEmpty) lens.paint(canvas, Offset(pad, ly + camera.height + small * 0.3));

      final rightW = math.max(params.width, filmDate.width);
      final rx = size.width - pad - rightW;
      final ry = blockY(params, filmDate);
      params.paint(canvas, Offset(rx, ry));
      if (filmDate.plainText.isNotEmpty) filmDate.paint(canvas, Offset(rx, ry + params.height + small * 0.3));
      if (rightW > 0 && camera.plainText.isNotEmpty) {
        final x = rx - pad * 0.6;
        canvas.drawLine(
          Offset(x, barTop + f.bottom * 0.28),
          Offset(x, barTop + f.bottom * 0.72),
          Paint()
            ..color = sub
            ..strokeWidth = math.max(1, f.bottom * 0.012),
        );
      }
    case FrameStyle.polaroid:
    case FrameStyle.blurCard:
      // 居中两行：设备 / 参数。
      final color = spec.frame == FrameStyle.blurCard ? const Color(0xFFF5F5F5) : _textColorOn(spec.backgroundColor);
      final base = spec.frameWidth * size.shortestSide;
      final l1 = _tp(info.deviceLine(fields), base * 0.7, color, bold: true, align: TextAlign.center)
        ..layout(maxWidth: content.width);
      final line2 = [info.value('film', fields), info.paramLine(fields), info.value('date', fields)]
          .where((s) => s.isNotEmpty)
          .join('  ');
      final l2 = _tp(line2, base * 0.5, color.withValues(alpha: 0.75), align: TextAlign.center)
        ..layout(maxWidth: content.width);
      final gap = base * 0.2;
      final h = (l1.plainText.isEmpty ? 0 : l1.height) + (l2.plainText.isEmpty ? 0 : l2.height) +
          (l1.plainText.isNotEmpty && l2.plainText.isNotEmpty ? gap : 0);
      var y = content.bottom + (size.height - content.bottom - h) / 2;
      if (l1.plainText.isNotEmpty) {
        l1.paint(canvas, Offset(size.width / 2 - l1.width / 2, y));
        y += l1.height + gap;
      }
      if (l2.plainText.isNotEmpty) l2.paint(canvas, Offset(size.width / 2 - l2.width / 2, y));
    default:
      break;
  }
}

void _paintImage(Canvas canvas, Rect r, ui.Image img, LayoutSpec spec, Slot slot, [double radius = 0]) {
  final src = Size(img.width.toDouble(), img.height.toDouble());
  final fit = spec.fitMode == FitMode.crop ? BoxFit.cover : BoxFit.contain;
  final fitted = applyBoxFit(fit, src, r.size);
  final srcRect = Alignment.center.inscribe(fitted.source, Offset.zero & src);
  final dst = Alignment.center.inscribe(fitted.destination * slot.scale, r).shift(slot.offset);

  canvas.save();
  if (radius > 0) {
    canvas.clipRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)));
  } else {
    canvas.clipRect(r);
  }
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
