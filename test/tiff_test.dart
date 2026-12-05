import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/big_image.dart';
import 'package:frame_studio/core/tiff_decode.dart';
import 'package:image/image.dart' as img;

void main() {
  test('16 位 TIFF 能导入，切图导出保留 16 位', () async {
    final src = img.Image(width: 300, height: 200, format: img.Format.uint16);
    img.fill(src, color: img.ColorUint16.rgb(40000, 20000, 1000));
    final dir = Directory.systemTemp.createTempSync('fs_tiff');
    final path = '${dir.path}/scan.tif';
    File(path).writeAsBytesSync(img.encodeTiff(src));

    final t = await decodeTiffFile(path);
    expect(t.image.width, 300);
    expect(t.image.height, 200);
    expect(t.bitsPerChannel, 16);

    final tiles = await splitFileCpu(SplitTask(
      path: path, cols: 1, rows: 1, cellW: 3, cellH: 2, focusX: 0, focusY: 0, zoom: 1,
    ));
    final out = img.decodePng(tiles.single)!;
    expect(out.width, 300);
    expect(out.bitsPerChannel, 16);
    dir.deleteSync(recursive: true);
  });
}
