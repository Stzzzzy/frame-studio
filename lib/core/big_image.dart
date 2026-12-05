import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

import 'split.dart';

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
  });

  final String path;
  final int cols, rows;
  final double cellW, cellH, focusX, focusY, zoom;

  /// 给出时直接写文件并返回空列表；否则返回每块的 PNG 数据。
  final List<String>? outPaths;
}

Future<List<Uint8List>> splitFileCpu(SplitTask t) => Isolate.run(() => _splitFile(t));

List<Uint8List> _splitFile(SplitTask t) {
  final decoded = img.decodeImage(File(t.path).readAsBytesSync());
  if (decoded == null) throw Exception('无法解码 ${t.path}');
  final src = img.bakeOrientation(decoded); // 按 EXIF 方向转正，和预览一致
  final crop = cropRectFor(
    Size(src.width.toDouble(), src.height.toDouble()),
    t.cols * t.cellW / (t.rows * t.cellH),
    Offset(t.focusX, t.focusY),
    t.zoom,
  );
  final tw = crop.width / t.cols, th = crop.height / t.rows;
  final out = <Uint8List>[];
  var k = 0;
  for (var r = 0; r < t.rows; r++) {
    for (var c = 0; c < t.cols; c++) {
      final x = (crop.left + c * tw).round(), y = (crop.top + r * th).round();
      final tile = img.copyCrop(src, x: x, y: y, width: tw.round(), height: th.round());
      final png = img.encodePng(tile, level: 4); // PNG 无损
      if (t.outPaths != null) {
        File(t.outPaths![k]).writeAsBytesSync(png);
      } else {
        out.add(png);
      }
      k++;
    }
  }
  return out;
}
