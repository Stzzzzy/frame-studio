import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'layout_spec.dart';

/// 两行文字区域的高度（像素）。
double _textBlockH(Size size, LayoutSpec spec) => size.shortestSide * 0.08 * spec.textScale;

/// 印框尺寸（像素）。有文字时底边按字号加高。
({double side, double top, double bottom}) _frameMetrics(Size size, LayoutSpec spec) {
  final fw = spec.frameWidth * size.shortestSide;
  final t = spec.hasText ? _textBlockH(size, spec) : 0.0;
  return switch (spec.frame) {
    FrameStyle.none => (side: 0.0, top: 0.0, bottom: 0.0),
    FrameStyle.even => (side: fw, top: fw, bottom: spec.hasText ? fw * 0.6 + t : fw),
    FrameStyle.polaroid => (side: fw, top: fw, bottom: math.max(fw * 3, t + fw)),
    // 参数栏：左右上不留边，底部一条信息栏。
    FrameStyle.exifBar => (side: 0.0, top: 0.0, bottom: math.max(size.shortestSide * 0.06, t * 1.45)),
    FrameStyle.blurCard => (side: fw * 2, top: fw * 2, bottom: spec.hasText ? fw + t : fw * 2),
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

/// 文字块：若干行，第一行粗体。
List<TextPainter> _block(List<String> lines, double big, double small, Color color, TextAlign align, double maxW) {
  final out = <TextPainter>[];
  for (final l in lines.where((l) => l.trim().isNotEmpty)) {
    final first = out.isEmpty;
    out.add(_tp(l, first ? big : small, first ? color : color.withValues(alpha: 0.7), bold: first, align: align)
      ..layout(maxWidth: maxW));
  }
  return out;
}

double _blockHeight(List<TextPainter> b, double lineGap) =>
    b.fold<double>(0, (h, t) => h + t.height) + (b.length > 1 ? lineGap * (b.length - 1) : 0);

/// 在 [area] 内按对齐方式画文字块（垂直居中）。
void _paintBlock(Canvas canvas, List<TextPainter> b, Rect area, CaptionAlign align, double lineGap) {
  var y = area.top + (area.height - _blockHeight(b, lineGap)) / 2;
  for (final t in b) {
    final x = switch (align) {
      CaptionAlign.left || CaptionAlign.split => area.left,
      CaptionAlign.center => area.center.dx - t.width / 2,
      CaptionAlign.right => area.right - t.width,
    };
    t.paint(canvas, Offset(x, y));
    y += t.height + lineGap;
  }
}

void _paintText(Canvas canvas, Size size, LayoutSpec spec) {
  final info = spec.info!;
  final fields = spec.fields;
  final f = _frameMetrics(size, spec);
  final content = contentRect(size, spec);
  final big = size.shortestSide * 0.026 * spec.textScale;
  final small = size.shortestSide * 0.019 * spec.textScale;
  final lineGap = small * 0.35;
  final color = spec.frame == FrameStyle.blurCard ? const Color(0xFFF5F5F5) : _textColorOn(spec.backgroundColor);

  // 文字区域：印框底边。参数栏左右留出内边距。
  final pad = spec.frame == FrameStyle.exifBar ? size.shortestSide * 0.035 : 0.0;
  final left = spec.frame == FrameStyle.exifBar ? pad : content.left;
  final right = spec.frame == FrameStyle.exifBar ? size.width - pad : content.right;
  final area = Rect.fromLTRB(left, size.height - f.bottom, right, size.height - (spec.frame == FrameStyle.exifBar ? 0 : f.side * 0.3));

  final align = spec.effectiveAlign;
  final device = [info.value('camera', fields), info.value('lens', fields)];
  final params = [info.paramLine(fields), info.filmDateLine(fields)];

  if (align == CaptionAlign.split) {
    // 左：机身 / 镜头；右：参数 / 胶卷 · 日期；两侧都有内容时中间画分隔线。
    final half = area.width / 2 - big;
    final lb = _block(device, big, small, color, TextAlign.left, half);
    final rb = _block(params, big, small, color, TextAlign.right, half);
    if (lb.isEmpty || rb.isEmpty) {
      // 只有一侧有内容（例如胶片只填了胶卷），就放在左侧，字号不缩小。
      _paintBlock(canvas, lb.isEmpty ? rb : lb, area, CaptionAlign.left, lineGap);
      return;
    }
    _paintBlock(canvas, lb, area, CaptionAlign.left, lineGap);
    final rw = rb.fold<double>(0, (w, t) => math.max(w, t.width));
    final rArea = Rect.fromLTRB(area.right - rw, area.top, area.right, area.bottom);
    _paintBlock(canvas, rb, rArea, CaptionAlign.left, lineGap);
    final x = rArea.left - big * 0.8;
    final h = _blockHeight(rb, lineGap);
    canvas.drawLine(
      Offset(x, area.center.dy - h / 2),
      Offset(x, area.center.dy + h / 2),
      Paint()
        ..color = color.withValues(alpha: 0.4)
        ..strokeWidth = math.max(1, small * 0.08),
    );
    return;
  }

  // 两行：设备 / 胶卷 参数 日期
  final line2 = [info.value('film', fields), info.paramLine(fields), info.value('date', fields)]
      .where((s) => s.isNotEmpty)
      .join('   ');
  final ta = switch (align) {
    CaptionAlign.right => TextAlign.right,
    CaptionAlign.center => TextAlign.center,
    _ => TextAlign.left,
  };
  final b = _block([device.where((s) => s.isNotEmpty).join(' · '), line2], big, small, color, ta, area.width);
  _paintBlock(canvas, b, area, align, lineGap);
}

void _paintImage(Canvas canvas, Rect r, ui.Image img, LayoutSpec spec, Slot slot, [double radius = 0]) {
  final src = Size(img.width.toDouble(), img.height.toDouble());
  final fit = spec.fitMode == FitMode.crop ? BoxFit.cover : BoxFit.contain;
  final fitted = applyBoxFit(fit, src, r.size);
  // 裁切时按 focus 决定显示照片的哪一部分（可在预览里拖动调整）。
  final srcRect = Alignment(slot.focus.dx, slot.focus.dy).inscribe(fitted.source, Offset.zero & src);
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
