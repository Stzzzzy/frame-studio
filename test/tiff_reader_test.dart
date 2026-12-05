import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/big_image.dart';
import 'package:frame_studio/core/tiff_decode.dart';
import 'package:frame_studio/core/tiff_reader.dart';
import 'package:image/image.dart' as img;

// 测试样本由 tifffile 生成，模拟 Photoshop 的各种 TIFF 写法（37×23，像素值按公式可算）。
int r16(int x, int y) => (x * 1700 + y * 13) % 65536;
int g16(int x, int y) => (y * 2800 + x * 5) % 65536;
int b16(int x, int y) => (65535 - x * 1000 - y * 900) % 65536;

void expectRgb(img.Image im, {int shift = 0, int tol = 0, bool gray = false}) {
  expect(im.width, 37);
  expect(im.height, 23);
  for (var y = 0; y < 23; y += 1) {
    for (var x = 0; x < 37; x += 1) {
      final p = im.getPixel(x, y);
      final want = gray
          ? [r16(x, y), r16(x, y), r16(x, y)]
          : [r16(x, y) >> shift, g16(x, y) >> shift, b16(x, y) >> shift];
      expect((p.r.toInt() - want[0]).abs() <= tol, true, reason: 'R @$x,$y ${p.r} vs ${want[0]}');
      expect((p.g.toInt() - want[1]).abs() <= tol, true, reason: 'G @$x,$y');
      expect((p.b.toInt() - want[2]).abs() <= tol, true, reason: 'B @$x,$y');
    }
  }
}

void main() {
  const dir = 'test/fixtures';
  test('16 位 LZW + 水平预测器（Photoshop 默认存法）不再花屏', () {
    final r = readTiffFile('$dir/ps_rgb16_lzw_pred.tif');
    expect(r.bitsPerSample, 16);
    expectRgb(r.image);
  });
  test('16 位 ZIP + 预测器 + 分块 + 大端（Mac 字节序）', () {
    expectRgb(readTiffFile('$dir/ps_rgb16_zip_pred_tiled_be.tif').image);
  });
  test('16 位带透明通道', () {
    final im = readTiffFile('$dir/ps_rgba16_zip_pred.tif').image;
    expect(im.numChannels, 4);
    expectRgb(im);
    expect(im.getPixel(3, 0).a.toInt(), 1500);
  });
  test('8 位平面排列 LZW', () {
    final r = readTiffFile('$dir/ps_rgb8_planar_lzw.tif');
    expect(r.bitsPerSample, 8);
    expectRgb(r.image, shift: 8);
  });
  test('32 位浮点 + 浮点预测器', () {
    expectRgb(readTiffFile('$dir/ps_rgb32f_zip_pred3.tif').image, tol: 1);
  });
  test('16 位灰度 LZW + 预测器', () {
    expectRgb(readTiffFile('$dir/ps_gray16_lzw_pred.tif').image, gray: true);
  });
  test('旧样本仍然正确', () {
    expect(readTiffFile('$dir/rgb16.tif').image.width, 300);
    expect(readTiffFile('$dir/gray16.tif').image.width, 300);
  });
  test('导入和切图走同一个读取器，切出来像素正确且保留 16 位', () async {
    const path = '$dir/ps_rgb16_lzw_pred.tif';
    final t = await decodeTiffFile(path);
    expect(t.image.width, 37);
    var last = 0.0;
    final tiles = await splitFileCpu(
      SplitTask(path: path, cols: 1, rows: 1, cellW: 37, cellH: 23, focusX: 0, focusY: 0, zoom: 1),
      onProgress: (v) => last = v,
    );
    expect(last, closeTo(1, 1e-9));
    final out = img.decodePng(tiles.single)!;
    expect(out.bitsPerChannel, 16);
    expectRgb(out);
  });
}
