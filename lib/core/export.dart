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

/// “社交媒体（小文件）”导出：长边上限和 JPEG 质量。
/// 各平台展示时最长也就一两千像素（Instagram 1080 宽、小红书约 1440），2160 留有余量，看起来和原图一样清楚。
const kSocialLongSide = 2160;
const kSocialJpegQuality = 88;

/// 把一张图缩到社交媒体尺寸并编码成 JPEG（同步版本，可在后台线程里直接用）。
Uint8List socialJpeg(img.Image src) {
  var im = src;
  final long = math.max(im.width, im.height);
  if (long > kSocialLongSide) {
    im = im.width >= im.height
        ? img.copyResize(im, width: kSocialLongSide, interpolation: img.Interpolation.average)
        : img.copyResize(im, height: kSocialLongSide, interpolation: img.Interpolation.average);
  }
  if (im.numChannels == 4 || im.bitsPerChannel > 8) im = im.convert(numChannels: 3, format: img.Format.uint8);
  return img.encodeJpg(im, quality: kSocialJpegQuality);
}

/// 在后台线程把 RGBA 像素缩小并编码成社交媒体 JPEG。
Future<Uint8List> encodeSocialJpeg(Uint8List rgba, int w, int h) {
  final data = TransferableTypedData.fromList([rgba]);
  return Isolate.run(() => socialJpeg(img.Image.fromBytes(width: w, height: h, bytes: data.materialize(), numChannels: 4)));
}

/// 一张图里是否完全没有画出内容（所有像素都透明）。
bool isBlankRgba(Uint8List rgba) {
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] != 0) return false;
  }
  return true;
}

/// 按 LayoutSpec 渲染并编码：默认原分辨率 PNG；[social] 为 true 时长边不超过 [kSocialLongSide] 的 JPEG。
/// 大画布自动分块渲染；任何一块没画出来就报错。
/// [width] 为空时按原图像素计算。[onProgress] 收到 0~1。
Future<({Uint8List bytes, int width, int height})> renderLayoutImage(
  LayoutSpec spec,
  Map<String, ui.Image> images, {
  int? width,
  bool social = false,
  void Function(double)? onProgress,
  CancelToken? cancel,
}) async {
  var w = width ?? nativeExportWidth(spec, images);
  if (social) {
    final long = math.max(w.toDouble(), w / spec.aspect);
    if (long > kSocialLongSide) w = math.max(1, (w * kSocialLongSide / long).floor());
  }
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
      final (tile, px) = await renderTile(0, 0, w, h, 1);
      try {
        onProgress?.call(0.6);
        cancel?.check();
        if (social) {
          final jpg = await encodeSocialJpeg(px, w, h);
          onProgress?.call(1);
          return (bytes: jpg, width: w, height: h);
        }
        final png = await tile.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) throw ExportError('PNG 编码失败（$w×$h）。');
        onProgress?.call(1);
        return (bytes: png.buffer.asUint8List(), width: w, height: h);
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
    final bytes = social ? await encodeSocialJpeg(rgba, w, h) : await _encodeInBackground(rgba, w, h);
    cancel?.check();
    onProgress?.call(1);
    return (bytes: bytes, width: w, height: h);
  } finally {
    picture.dispose();
  }
}

/// 同时最多跑 [concurrency] 个任务（按顺序领取）。任何一个出错就不再领新任务，并把错误抛出。
/// 批量导出用：一张在显卡上渲染时，另一张可以在后台压缩、写盘，互不等待。
Future<void> runPool(int count, int concurrency, Future<void> Function(int i) task) async {
  var next = 0;
  Object? error;
  StackTrace? stack;
  Future<void> worker() async {
    while (error == null && next < count) {
      final i = next++;
      try {
        await task(i);
      } catch (e, st) {
        error ??= e;
        stack ??= st;
      }
    }
  }

  await Future.wait([for (var k = 0; k < concurrency && k < count; k++) worker()]);
  if (error != null) Error.throwWithStackTrace(error!, stack!);
}
