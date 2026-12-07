import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

import 'export.dart';
import 'split.dart';
import 'tiff_decode.dart';

/// 显卡单张纹理的安全上限（多数 Windows 显卡 / iPhone 为 16384）。超过的图在界面里用缩小版预览。
const kMaxGpuSide = 16384;

/// 超大图预览用的长边。
const kPreviewSide = 8192;

/// 超过这个像素数也用缩小版预览（避免显存占用过大）。
const kMaxGpuPixels = 120000000;

/// 不解码，只读图片尺寸。
Future<({int width, int height})> encodedSize(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buffer);
  final out = (width: desc.width, height: desc.height);
  desc.dispose();
  buffer.dispose();
  return out;
}

bool needsPreviewDownscale(int w, int h) =>
    w > kMaxGpuSide || h > kMaxGpuSide || w * h > kMaxGpuPixels;

/// 候选区里平时用的“工作尺寸”：长边不超过这个值，预览和编辑都够用。
/// 一张 4500 万像素的照片按原尺寸放在内存里要约 200 MB，工作尺寸只要约 36 MB；导出时再读原图。
const kWorkSide = 3072;

/// 按长边 [maxSide] 解码（原图更小时按原尺寸）。返回解码后的图和原图尺寸（已按 EXIF 方向转正）。
Future<({ui.Image image, int origWidth, int origHeight})> decodeScaled(Uint8List bytes, int maxSide) async {
  final size = await encodedSize(bytes);
  final shrink = math.max(size.width, size.height) > maxSide;
  final image = (await (await ui.instantiateImageCodec(
    bytes,
    targetWidth: shrink && size.width >= size.height ? maxSide : null,
    targetHeight: shrink && size.height > size.width ? maxSide : null,
  )).getNextFrame()).image;
  // 解码器会按 EXIF 方向转正，宽高可能对调：按长边比例换算原图尺寸。
  final k = math.max(size.width, size.height) / math.max(image.width, image.height);
  return (image: image, origWidth: (image.width * k).round(), origHeight: (image.height * k).round());
}

/// 导出用的原图：普通照片按原始像素解码；超过显卡上限的超大图用长边 [kPreviewSide] 的缩小版。
Future<ui.Image> decodeForExport(String path) async {
  if (isTiff(path)) {
    final t = await decodeTiffFile(path, maxSide: kPreviewSide);
    t.thumb.dispose();
    return t.image;
  }
  final bytes = await File(path).readAsBytes();
  final size = await encodedSize(bytes);
  final maxSide = needsPreviewDownscale(size.width, size.height) ? kPreviewSide : 1 << 30;
  return (await decodeScaled(bytes, maxSide)).image;
}

/// CPU 切图支持的格式（HEIC 不支持，走显卡路径）。
bool cpuSplitSupported(String path) {
  final ext = path.split('.').last.toLowerCase();
  return const {'jpg', 'jpeg', 'png', 'tif', 'tiff', 'bmp', 'webp'}.contains(ext);
}

/// 切图任务：在后台线程用 CPU 按原图全分辨率切，不受显卡尺寸限制。
class SplitTask {
  SplitTask({
    required this.path,
    required this.cols,
    required this.rows,
    required this.cellW,
    required this.cellH,
    required this.focusX,
    required this.focusY,
    required this.zoom,
    this.outPaths,
    this.social = false,
  });

  /// 社交媒体（小文件）：每块长边不超过 2160 的 JPEG；否则原分辨率 PNG。
  final bool social;

  final String path;
  final int cols, rows;
  final double cellW, cellH, focusX, focusY, zoom;

  /// 给出时直接写文件并返回空列表；否则返回每块的 PNG 数据。
  final List<String>? outPaths;
}

/// 在后台线程切图；[onProgress] 收到 0~1 的进度（解码约占 30%，其余按块平均）。
/// [cancel] 被取消时立刻结束后台线程并抛出 [ExportCancelled]。
Future<List<Uint8List>> splitFileCpu(SplitTask t, {void Function(double)? onProgress, CancelToken? cancel}) async {
  final port = ReceivePort();
  final errPort = ReceivePort();
  final iso = await Isolate.spawn(_splitEntry, (t, port.sendPort), onError: errPort.sendPort);
  final done = Completer<List<Uint8List>>();
  errPort.listen((m) {
    if (!done.isCompleted) done.completeError(Exception('切图失败：${(m as List).first}'));
  });
  port.listen((m) {
    if (m is double) {
      onProgress?.call(m);
    } else if (m is List<TransferableTypedData>) {
      if (!done.isCompleted) done.complete([for (final d in m) d.materialize().asUint8List()]);
    } else if (m is String) {
      if (!done.isCompleted) done.completeError(Exception(m));
    }
  });
  final watch = Timer.periodic(const Duration(milliseconds: 100), (_) {
    if ((cancel?.isCancelled ?? false) && !done.isCompleted) done.completeError(ExportCancelled());
  });
  try {
    return await done.future;
  } finally {
    watch.cancel();
    port.close();
    errPort.close();
    iso.kill();
  }
}

void _splitEntry((SplitTask, SendPort) args) {
  final (t, send) = args;
  try {
    final out = _splitFile(t, (p) => send.send(p));
    send.send([for (final b in out) TransferableTypedData.fromList([b])]);
  } catch (e) {
    send.send('切图失败：$e');
  }
}

List<Uint8List> _splitFile(SplitTask t, [void Function(double)? progress]) {
  progress?.call(0.02);
  final decoded = isTiff(t.path) ? readTiffImage(t.path).$1 : img.decodeImage(File(t.path).readAsBytesSync());
  if (decoded == null) throw Exception('无法解码 ${t.path}');
  final src = img.bakeOrientation(decoded); // 按 EXIF 方向转正，和预览一致
  progress?.call(0.3);
  final crop = cropRectFor(
    Size(src.width.toDouble(), src.height.toDouble()),
    t.cols * t.cellW / (t.rows * t.cellH),
    Offset(t.focusX, t.focusY),
    t.zoom,
  );
  final tw = crop.width / t.cols, th = crop.height / t.rows;
  final out = <Uint8List>[];
  final total = t.cols * t.rows;
  var k = 0;
  for (var r = 0; r < t.rows; r++) {
    for (var c = 0; c < t.cols; c++) {
      final x = (crop.left + c * tw).round(), y = (crop.top + r * th).round();
      final tile = img.copyCrop(src, x: x, y: y, width: tw.round(), height: th.round());
      final png = t.social ? socialJpeg(tile) : img.encodePng(tile, level: 4); // PNG 无损
      if (t.outPaths != null) {
        File(t.outPaths![k]).writeAsBytesSync(png);
      } else {
        out.add(png);
      }
      k++;
      progress?.call(0.3 + 0.7 * k / total);
    }
  }
  return out;
}
