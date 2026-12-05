import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/big_image.dart';
import 'package:frame_studio/core/tiff_decode.dart';
import 'package:image/image.dart' as img;

void main() {
  // 测试用的 16 位 TIFF：灰度（PIL 生成）和 RGB 无压缩（模拟扫描仪输出）。
  for (final name in ['gray16.tif', 'rgb16.tif']) {
    test('16 位 TIFF（$name）能导入，切图导出保留 16 位', () async {
      final path = 'test/fixtures/$name';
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
    });
  }
}
