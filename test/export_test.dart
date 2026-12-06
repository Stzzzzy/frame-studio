import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frame_studio/core/export.dart';
import 'package:frame_studio/core/layout_spec.dart';

void main() {
  test('isBlankRgba：全透明才算空白', () {
    expect(isBlankRgba(Uint8List(16)), isTrue);
    expect(isBlankRgba(Uint8List.fromList([0, 0, 0, 0, 0, 0, 0, 255])), isFalse);
  });

  test('大画布分块渲染：尺寸正确、拼接处颜色连续', () async {
    // 宽 4500 > 4096，会分成两块；背景纯红，拼接两侧都应是红色。
    const spec = LayoutSpec(aspect: 4500 / 200, slots: [], backgroundColor: Color(0xFFFF0000));
    final out = await renderLayoutImage(spec, const {}, width: 4500);
    expect((out.width, out.height), (4500, 200));
    final back = (await (await ui.instantiateImageCodec(out.bytes)).getNextFrame()).image;
    final px = (await back.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    for (final x in [0, 4095, 4096, 4499]) {
      final i = (100 * 4500 + x) * 4;
      expect([px.getUint8(i), px.getUint8(i + 1), px.getUint8(i + 2), px.getUint8(i + 3)], [255, 0, 0, 255], reason: 'x=$x');
    }
  });

  test('社交媒体导出：长边不超过 2160，输出 JPEG', () async {
    const spec = LayoutSpec(aspect: 2, slots: [], backgroundColor: Color(0xFF3366CC));
    final out = await renderLayoutImage(spec, const {}, width: 6000, social: true);
    expect((out.width, out.height), (2160, 1080));
    expect(out.bytes.sublist(0, 2), [0xFF, 0xD8]); // JPEG 文件头
  });

  test('取消后不再继续导出', () async {
    const spec = LayoutSpec(aspect: 1, slots: []);
    final cancel = CancelToken()..cancel();
    expect(() => renderLayoutImage(spec, const {}, width: 100, cancel: cancel), throwsA(isA<ExportCancelled>()));
  });
}
