import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/big_image.dart';
import 'package:image/image.dart' as img;

void main() {
  test('超过显卡上限的图判定为需要缩小预览', () {
    expect(needsPreviewDownscale(6000, 4000), isFalse);
    expect(needsPreviewDownscale(40000, 6000), isTrue); // 长图
    expect(needsPreviewDownscale(12000, 12000), isTrue); // 1.44 亿像素
  });

  test('CPU 切超长图：按原图像素切 3 块', () async {
    // 20000×2000 的长图，超过 16384，显卡路径切不了。
    final big = img.Image(width: 20000, height: 2000);
    final dir = Directory.systemTemp.createTempSync('fs_test');
    final path = '${dir.path}/long.png';
    File(path).writeAsBytesSync(img.encodePng(big, level: 1));
    final tiles = await splitFileCpu(SplitTask(
      path: path, cols: 3, rows: 1, cellW: 1, cellH: 1, focusX: 0, focusY: 0, zoom: 1,
    ));
    expect(tiles, hasLength(3));
    final t = img.decodePng(tiles.first)!;
    expect(t.width, 2000);
    expect(t.height, 2000);
    dir.deleteSync(recursive: true);
  });
}
