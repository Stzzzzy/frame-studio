import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

import 'layout_spec.dart';
import 'renderer.dart';

/// 用户点了“取消导出”。
class ExportCancelled implements Exception {
  @override
  String toString() => '已取消导出';
}

/// 导出时出现的、需要告诉用户的具体错误（不再静默导出一张黑图）。
class ExportError implements Exception {
  ExportError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 取消标记：导出过程中在各个步骤之间检查。
class CancelToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
  void check() {
    if (_cancelled) throw ExportCancelled();
  }
}

/// 一次交给显卡渲染的最大块边长。
/// 显卡一次画太大的画布（例如 1 万 × 1 万像素）会静默失败，得到一张全透明的图（看起来是黑的），
/// 所以大画布按块渲染，再在内存里拼起来。
const kRenderTileSide = 4096;

/// 导出画布的总像素上限。
const kMaxExportPixels = 150000000;

/// 在后台线程编码 PNG（单独的顶层函数，避免把界面里的对象带进后台线程）。
Future<Uint8List> _encodeInBackground(Uint8List rgba, int w, int h) {
  final data = TransferableTypedData.fromList([rgba]);
  return Isolate.run(() {
    final bytes = data.materialize();
    final image = img.Image.fromBytes(width: w, height: h, bytes: bytes, numChannels: 4);
    return img.encodePng(image, level: 4);
  });
}

/// 一张图里是否完全没有画出内容（所有像素都透明）。
bool isBlankRgba(Uint8List rgba) {
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] != 0) return false;
  }
  return true;
}

/// 按 LayoutSpec 渲染并编码成 PNG。大画布自动分块渲染；任何一块没画出来就报错。
/// [width] 为空时按原图像素计算。[onProgress] 收到 0~1。
Future<({Uint8List png, int width, int height})> renderLayoutPng(
  LayoutSpec spec,
  Map<String, ui.Image> images, {
  int? width,
  void Function(double)? onProgress,
  CancelToken? cancel,
}) async {
  var w = width ?? nativeExportWidth(spec, images);
  // 总像素数上限（约 1.5 亿），避免内存不够。
  if (w * (w / spec.aspect) > kMaxExportPixels) w = math.sqrt(kMaxExportPixels * spec.aspect).floor();
  final h = math.max(1, (w / spec.aspect).round());
  final rec = ui.PictureRecorder();
  paintLayout(Canvas(rec), Size(w.toDouble(), h.toDouble()), spec, images);
  final picture = rec.endRecording();
  // 背景色本身是透明时，透明结果是正常的，不算失败。
  final expectOpaque = spec.backgroundColor.a > 0;
  final cols = (w / kRenderTileSide).ceil(), rows = (h / kRenderTileSide).ceil();
  final total = cols * rows;

  Future<(ui.Image, Uint8List)> renderTile(int x, int y, int tw, int th, int k) async {
    final tr = ui.PictureRecorder();
    Canvas(tr)
      ..translate(-x.toDouble(), -y.toDouble())
      ..drawPicture(picture);
    final tp = tr.endRecording();
    final ui.Image tile;
    try {
      tile = await tp.toImage(tw, th);
    } catch (e) {
      throw ExportError('显卡渲染失败：第 $k/$total 块（$tw×$th，位置 $x,$y），画布 $w×$h。原因：$e');
    } finally {
      tp.dispose();
    }
    final bd = await tile.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) {
      tile.dispose();
      throw ExportError('读取渲染结果失败：第 $k/$total 块（$tw×$th），画布 $w×$h。');
    }
    final px = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
    if (expectOpaque && isBlankRgba(px)) {
      tile.dispose();
      throw ExportError('渲染结果是空白：第 $k/$total 块（$tw×$th，位置 $x,$y）显卡没有画出任何内容，画布 $w×$h。'
          '没有保存这张图，避免得到一张黑图。');
    }
    return (tile, px);
  }

  try {
    cancel?.check();
    if (total == 1) {
      // 小画布：一次渲染，直接用系统的 PNG 编码（快）。
      final (tile, _) = await renderTile(0, 0, w, h, 1);
      try {
        onProgress?.call(0.6);
        cancel?.check();
        final png = await tile.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) throw ExportError('PNG 编码失败（$w×$h）。');
        onProgress?.call(1);
        return (png: png.buffer.asUint8List(), width: w, height: h);
      } finally {
        tile.dispose();
      }
    }

    // 大画布：按块渲染，拼成一整张 RGBA，再在后台线程编码 PNG。
    final Uint8List rgba;
    try {
      rgba = Uint8List(w * h * 4);
    } catch (e) {
      throw ExportError('内存不足：$w×$h 的画布需要约 ${(w * h * 4 / 1e6).round()} MB 内存。原因：$e');
    }
    var k = 0;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        cancel?.check();
        k++;
        final x = c * kRenderTileSide, y = r * kRenderTileSide;
        final tw = math.min(kRenderTileSide, w - x), th = math.min(kRenderTileSide, h - y);
        final (tile, px) = await renderTile(x, y, tw, th, k);
        for (var row = 0; row < th; row++) {
          final dst = ((y + row) * w + x) * 4;
          rgba.setRange(dst, dst + tw * 4, px, row * tw * 4);
        }
        tile.dispose();
        onProgress?.call(0.6 * k / total);
      }
    }
    cancel?.check();
    onProgress?.call(0.65);
    final png = await _encodeInBackground(rgba, w, h);
    cancel?.check();
    onProgress?.call(1);
    return (png: png, width: w, height: h);
  } finally {
    picture.dispose();
  }
}
