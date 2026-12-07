import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'brand_style.dart';
import 'layout_spec.dart';
import 'shot_info.dart';

/// 两行文字区域的高度（像素）。
double _textBlockH(Size size, LayoutSpec spec) {
  // 行数多时文字带相应加高（左右两侧排版时按较多的那一侧算）。
  final info = spec.info;
  var n = 2;
  if (info != null) {
    final filled = spec.captionLines.where((l) => l.any((k) => info.value(k, spec.fields).isNotEmpty)).length;
    n = spec.effectiveAlign == CaptionAlign.split ? (filled + 1) ~/ 2 : filled;
  }
  final rowsFactor = n <= 2 ? 1.0 : 1 + 0.42 * (n - 2);
  return size.shortestSide * 0.08 * spec.textScale * rowsFactor;
}

/// 印框尺寸（像素）。有文字时底边按字号加高。
({double side, double top, double bottom}) _frameMetrics(Size size, LayoutSpec spec) {
  final fw = spec.frameWidth * size.shortestSide;
  final t = spec.hasText ? _textBlockH(size, spec) : 0.0;
  return switch (spec.frame) {
    // 无框：参数放照片下方时留一条文字带；叠在照片上时不占地方。
    FrameStyle.none => (side: 0.0, top: 0.0, bottom: spec.hasText && !spec.overlayText ? t * 1.35 : 0.0),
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
    final z = spec.slots[i].scale;
    final crop = spec.fitMode == FitMode.crop;
    // 裁切模式下放大 = 取原图更小的一块，导出宽度按这块的像素算（不会凭空放大）。
    final srcW = crop ? fitted.source.width / math.max(1.0, z) : fitted.source.width;
    final dstW = crop ? fitted.destination.width : fitted.destination.width * z;
    if (dstW > 0) scale = math.max(scale, srcW / dstW);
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
  // 模糊卡片，或“完整 + 模糊”放进平台比例：用照片放大模糊铺满整张画布（只有一层背景，不会套两层边）。
  final blurAll = spec.frame == FrameStyle.blurCard ||
      (spec.fitMode == FitMode.fill && spec.background == FillBackground.blur && spec.slots.length == 1 && spec.contentAspect != null);
  if (blurAll && firstImg != null) {
    final src = Size(firstImg.width.toDouble(), firstImg.height.toDouble());
    final cover = applyBoxFit(BoxFit.cover, src, size);
    canvas.save();
    canvas.clipRect(full);
    canvas.drawImageRect(
      firstImg,
      Alignment.center.inscribe(cover.source, Offset.zero & src),
      full.inflate(size.shortestSide * 0.05),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(sigmaX: size.shortestSide / 25 * spec.blurStrength, sigmaY: size.shortestSide / 25 * spec.blurStrength),
    );
    if (spec.frame == FrameStyle.blurCard) canvas.drawRect(full, Paint()..color = const Color(0x33000000));
    canvas.restore();
  }

  final rects = slotRects(size, spec);
  // 照片圆角：默认直角，可在设置里调。
  final radius = spec.cornerRadius * size.shortestSide;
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

  if (spec.hasText) {
    _paintText(canvas, size, spec, images);
    _shadows = null;
  }
}

Color _textColorOn(Color bg) => bg.computeLuminance() > 0.5 ? const Color(0xFF1E1E1E) : const Color(0xFFF2F2F2);

/// 一行里的一段：文字或 Logo 图片。
class _Seg {
  _Seg.text(TextPainter this.tp, {this.skew = 0})
      : img = null,
        width = tp.width,
        height = tp.height;
  _Seg.image(ui.Image this.img, double h)
      : tp = null,
        skew = 0,
        height = h,
        width = h * img.width / img.height;
  final TextPainter? tp;
  final ui.Image? img;
  final double skew;
  final double width;
  final double height;
}

class _Line {
  _Line(this.segs, this.gap);
  final List<_Seg> segs;
  final double gap;
  bool get isEmpty => segs.isEmpty;
  double get width => segs.fold<double>(0, (w, s) => w + s.width) + (segs.length > 1 ? gap * (segs.length - 1) : 0);
  double get height => segs.fold<double>(0, (h, s) => math.max(h, s.height));

  void paint(Canvas canvas, Offset topLeft) {
    var x = topLeft.dx;
    final h = height;
    for (final s in segs) {
      final y = topLeft.dy + (h - s.height) / 2;
      if (s.tp != null && s.skew != 0) {
        // 以文字底边为轴倾斜，看起来像斜体。
        canvas.save();
        canvas.translate(x, y + s.height);
        canvas.skew(-s.skew, 0);
        s.tp!.paint(canvas, Offset(0, -s.height));
        canvas.restore();
      } else if (s.tp != null) {
        s.tp!.paint(canvas, Offset(x, y));
      } else {
        final img = s.img!;
        canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
            Rect.fromLTWH(x, y, s.width, s.height), Paint()..filterQuality = FilterQuality.high);
      }
      x += s.width + gap;
    }
  }
}

/// 当前这段文字的阴影（_paintText 里设置；绘制在单线程里进行）。
List<Shadow>? _shadows;

TextPainter _text(String text, double size, Color color,
    {String? font, double weight = 400, double width = 100, double spacing = 0.02, bool italic = false}) {
  return TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: size,
        height: 1.15,
        fontFamily: font,
        fontWeight: weight >= 600 ? FontWeight.w700 : FontWeight.w400,
        fontVariations: [ui.FontVariation('wght', weight), if (width != 100) ui.FontVariation('wdth', width)],
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        letterSpacing: size * spacing,
        shadows: _shadows,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
}

/// 品牌部分：有用户导入的 Logo 就画图片，否则用品牌风格文字；后面接型号。
List<_Seg> _brandSegs(String text, List<BrandStyle> brands, double size, Color color, Map<String, ui.Image> images,
    {bool film = false, double restWeight = 500, String? restFont}) {
  if (text.trim().isEmpty) return [];
  final sp = splitBrand(text, brands);
  final segs = <_Seg>[];
  final b = sp.brand;
  if (b != null) {
    final logo = images[logoKey(b.key, film: film)];
    if (logo != null) {
      segs.add(_Seg.image(logo, size * 1.15));
    } else {
      segs.add(_Seg.text(
          _text(b.text, size, b.color ?? color,
              font: b.font, weight: b.weight, width: b.width, spacing: b.spacing, italic: b.italic),
          skew: b.skew));
    }
  }
  if (sp.rest.isNotEmpty) {
    segs.add(_Seg.text(_text(film ? sp.rest.toUpperCase() : sp.rest, size * (b == null ? 1 : 0.92), color,
        font: restFont ?? (film ? 'Oswald' : 'Montserrat'), weight: restWeight, spacing: film ? 0.08 : 0.02)));
  }
  return segs;
}

/// 把若干行垂直居中画在 [area] 里。
void _paintLines(Canvas canvas, List<_Line> lines, Rect area, CaptionAlign align, double lineGap) {
  final ls = lines.where((l) => !l.isEmpty).toList();
  final total = ls.fold<double>(0, (h, l) => h + l.height) + (ls.length > 1 ? lineGap * (ls.length - 1) : 0);
  var y = area.top + (area.height - total) / 2;
  for (final l in ls) {
    final x = switch (align) {
      CaptionAlign.left || CaptionAlign.split => area.left,
      CaptionAlign.center => area.center.dx - l.width / 2,
      CaptionAlign.right => area.right - l.width,
    };
    l.paint(canvas, Offset(x, y));
    y += l.height + lineGap;
  }
}

double _linesHeight(List<_Line> lines, double lineGap) {
  final ls = lines.where((l) => !l.isEmpty).toList();
  return ls.fold<double>(0, (h, l) => h + l.height) + (ls.length > 1 ? lineGap * (ls.length - 1) : 0);
}

double _linesWidth(List<_Line> lines) => lines.fold<double>(0, (w, l) => math.max(w, l.width));

void _paintText(Canvas canvas, Size size, LayoutSpec spec, Map<String, ui.Image> images) {
  final info = spec.info!;
  final fields = spec.fields;
  final f = _frameMetrics(size, spec);
  final content = contentRect(size, spec);
  final big = size.shortestSide * 0.026 * spec.textScale;
  final small = size.shortestSide * 0.019 * spec.textScale;
  final lineGap = small * 0.4;
  final segGap = small * 0.5;
  final overlay = spec.overlayText;
  final blurBg = spec.frame == FrameStyle.blurCard ||
      (spec.fitMode == FitMode.fill && spec.background == FillBackground.blur && spec.contentAspect != null);
  final color = spec.textColor ??
      (overlay || blurBg ? const Color(0xFFF5F5F5) : _textColorOn(spec.backgroundColor));
  final sub = color.withValues(alpha: 0.75);
  final font = spec.textFont;
  // 叠在照片上 / 模糊背景时给文字加柔和阴影，保证看得清。
  _shadows = overlay || blurBg
      ? [Shadow(color: const Color(0x99000000), blurRadius: small * 0.6, offset: Offset(0, small * 0.08))]
      : null;

  final Rect area;
  if (overlay) {
    final pad = content.shortestSide * 0.045;
    final h = _textBlockH(size, spec);
    area = spec.captionPlace == CaptionPlace.overlayTop
        ? Rect.fromLTWH(content.left + pad, content.top + pad * 0.6, content.width - 2 * pad, h)
        : Rect.fromLTWH(content.left + pad, content.bottom - pad * 0.6 - h, content.width - 2 * pad, h);
  } else {
    // 文字带紧贴在照片下方（照片放进平台比例居中时，不会和照片隔开）。
    final pad = spec.frame == FrameStyle.exifBar ? size.shortestSide * 0.035 : 0.0;
    final left = spec.frame == FrameStyle.exifBar ? pad : content.left;
    final right = spec.frame == FrameStyle.exifBar ? size.width - pad : content.right;
    final bottomEdge = math.min(size.height, content.bottom + f.bottom);
    area = Rect.fromLTRB(left, content.bottom,
        right, bottomEdge - (spec.frame == FrameStyle.exifBar || spec.frame == FrameStyle.none ? 0 : f.side * 0.3));
  }

  final film = info.value('film', fields);
  final lineKeys = {for (final l in spec.captionLines) ...l};

  // 胶片照片的日期用橙色等宽字体，像胶片机的日期印。
  _Seg? dateSeg(String date, double sz) => date.isEmpty
      ? null
      : _Seg.text(_text(date, sz * 0.95, film.isNotEmpty ? const Color(0xFFF08A24) : sub,
          font: 'SpaceMono', weight: 700, spacing: 0.04));

  /// 一行：按用户排好的字段顺序拼起来；相邻的焦距/光圈/快门/ISO 合成一段“35mm f/8 1/125s ISO400”。
  List<_Seg> rowSegs(List<String> keys, bool bigRow) {
    final sz = bigRow ? big : small;
    final c = bigRow ? color : sub;
    final segs = <_Seg>[];
    final pending = <String>{};
    void flushParams() {
      if (pending.isEmpty) return;
      final p = info.paramLine({...pending, if (lineKeys.contains('film')) 'film'});
      if (p.isNotEmpty) segs.add(_Seg.text(_text(p, sz, c, font: font, weight: bigRow ? 600 : 500)));
      pending.clear();
    }

    for (final k in keys) {
      if (ShotInfo.paramKeys.contains(k)) {
        pending.add(k);
        continue;
      }
      flushParams();
      final v = info.value(k, fields);
      if (v.isEmpty) continue;
      switch (k) {
        case 'camera':
          segs.addAll(_brandSegs(v, cameraBrands, sz, color, images, restWeight: bigRow ? 600 : 500, restFont: font));
        case 'film':
          segs.addAll(_brandSegs(v, filmBrands, sz, color, images, film: true));
        case 'date':
          segs.add(dateSeg(v, sz)!);
        default: // 镜头
          final first = segs.isEmpty;
          segs.add(_Seg.text(_text(v, first ? sz : sz * 0.85, first ? c : sub, font: font, weight: 500)));
      }
    }
    flushParams();
    return segs;
  }

  /// 一列：第一行大字，其余小字。
  List<_Line> column(List<List<String>> rows) {
    final out = <_Line>[];
    for (final r in rows) {
      final segs = rowSegs(r, out.isEmpty);
      if (segs.isNotEmpty) out.add(_Line(segs, out.isEmpty ? segGap : segGap * 1.3));
    }
    return out;
  }

  final rows = spec.captionLines.where((l) => l.isNotEmpty).toList();
  final align = spec.effectiveAlign;
  if (align == CaptionAlign.split) {
    // 左右两侧：前一半行在左，后一半在右，中间一条分隔线。
    final k = (rows.length + 1) ~/ 2;
    final leftLines = column(rows.sublist(0, k));
    final rightLines = column(rows.sublist(k));
    if (leftLines.isEmpty || rightLines.isEmpty) {
      // 只有一侧有内容（例如胶片只填了胶卷），放左侧并用大字。
      _paintLines(canvas, column(rows), area, CaptionAlign.left, lineGap);
      return;
    }
    final rh = _linesHeight(rightLines, lineGap);
    _paintLines(canvas, leftLines, area, CaptionAlign.left, lineGap);
    final rw = _linesWidth(rightLines);
    final rArea = Rect.fromLTRB(area.right - rw, area.top, area.right, area.bottom);
    _paintLines(canvas, rightLines, rArea, CaptionAlign.left, lineGap);
    final x = rArea.left - big * 0.8;
    canvas.drawLine(
      Offset(x, area.center.dy - rh / 2),
      Offset(x, area.center.dy + rh / 2),
      Paint()
        ..color = color.withValues(alpha: 0.4)
        ..strokeWidth = math.max(1, small * 0.08),
    );
    return;
  }

  _paintLines(canvas, column(rows), area, align, lineGap);
}

void _paintImage(Canvas canvas, Rect r, ui.Image img, LayoutSpec spec, Slot slot, [double radius = 0]) {
  final src = Size(img.width.toDouble(), img.height.toDouble());
  final fit = spec.fitMode == FitMode.crop ? BoxFit.cover : BoxFit.contain;
  final fitted = applyBoxFit(fit, src, r.size);
  // 裁切时按 focus 决定显示照片的哪一部分（可在预览里拖动调整）。
  final crop = spec.fitMode == FitMode.crop;
  // 裁切模式下的缩放：取原图中更小的一块铺满格子（focus 决定取哪里）。
  final z = crop ? math.max(1.0, slot.scale) : 1.0;
  final srcRect = Alignment(slot.focus.dx, slot.focus.dy).inscribe(fitted.source / z, Offset.zero & src);
  final dst = Alignment.center.inscribe(fitted.destination * (crop ? 1.0 : slot.scale), r).shift(slot.offset);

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
      Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: r.shortestSide / 20 * spec.blurStrength, sigmaY: r.shortestSide / 20 * spec.blurStrength),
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
