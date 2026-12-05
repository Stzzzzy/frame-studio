import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// 把一张图切成 cols×rows 块（如 3×3 九宫格发朋友圈）。
/// 先按 cols×cellW : rows×cellH 居中裁切，保证每块都是 cellW:cellH（默认正方形），
/// 再按从左到右、从上到下的顺序返回每一块。
Future<List<ui.Image>> splitImage(
  ui.Image src,
  int cols,
  int rows, {
  double cellW = 1,
  double cellH = 1,
  Offset focus = Offset.zero, // -1..1，调整裁切位置
  double zoom = 1, // 0.2..1，裁切框相对最大可用范围的大小
}) async {
  final srcSize = Size(src.width.toDouble(), src.height.toDouble());
  final crop = cropRectFor(srcSize, cols * cellW / (rows * cellH), focus, zoom);
  final tileW = crop.width / cols, tileH = crop.height / rows;
  final outW = tileW.round(), outH = tileH.round();

  final tiles = <ui.Image>[];
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      final rec = ui.PictureRecorder();
      Canvas(rec).drawImageRect(
        src,
        Rect.fromLTWH(crop.left + c * tileW, crop.top + r * tileH, tileW, tileH),
        Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      tiles.add(await rec.endRecording().toImage(outW, outH));
    }
  }
  return tiles;
}

/// 在 [src] 内取比例为 [aspect] 的裁切框：[zoom]=1 为最大，[focus] 控制位置（Alignment 坐标，-1..1）。
Rect cropRectFor(Size src, double aspect, [Offset focus = Offset.zero, double zoom = 1]) {
  final max = src.width / src.height > aspect
      ? Size(src.height * aspect, src.height)
      : Size(src.width, src.width / aspect);
  final size = max * zoom.clamp(0.05, 1.0);
  return Alignment(focus.dx, focus.dy).inscribe(size, Offset.zero & src);
}
