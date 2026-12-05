import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import 'tiff_reader.dart';

/// Flutter 自带的解码器不支持 TIFF：用 image 包在后台线程解码（支持 8/16 位、LZW/ZIP 压缩等常见扫描仪 TIFF），
/// 转成 8 位 RGBA 交给界面显示。超过 [maxSide] 的超大图同时缩小成预览版。
bool isTiff(String path) {
  final ext = path.split('.').last.toLowerCase();
  return ext == 'tif' || ext == 'tiff';
}

class DecodedTiff {
  DecodedTiff(this.image, this.thumb, this.origWidth, this.origHeight, this.bitsPerChannel);
  final ui.Image image;
  final ui.Image thumb;
  final int origWidth, origHeight;
  final int bitsPerChannel;
}

class _Raw {
  _Raw(this.w, this.h, this.pixels, this.tw, this.th, this.thumb, this.ow, this.oh, this.bits);
  final int w, h, tw, th, ow, oh, bits;
  final TransferableTypedData pixels, thumb;
}

_Raw _decode((String, int) args) {
  final (path, maxSide) = args;
  final (decoded, bits) = readTiffImage(path);
  var src = img.bakeOrientation(decoded);
  final ow = src.width, oh = src.height;
  // 超过显卡上限（长边 16384 或 1.2 亿像素）才缩小成预览版，其余保持原尺寸。
  if (math.max(ow, oh) > 16384 || ow * oh > 120000000) {
    src = ow >= oh ? img.copyResize(src, width: maxSide) : img.copyResize(src, height: maxSide);
  }
  // 16 位 / 灰度 / 带透明 → 统一 8 位 RGBA
  final rgba = src.convert(format: img.Format.uint8, numChannels: 4, alpha: 255);
  final thumb = img.copyResize(rgba, width: 240);
  return _Raw(
    rgba.width,
    rgba.height,
    TransferableTypedData.fromList([rgba.getBytes(order: img.ChannelOrder.rgba)]),
    thumb.width,
    thumb.height,
    TransferableTypedData.fromList([thumb.getBytes(order: img.ChannelOrder.rgba)]),
    ow,
    oh,
    bits,
  );
}

/// 先用自己的读取器（正确处理 Photoshop 的 16 位压缩 + 预测器），不支持的写法再退回 image 包。
(img.Image, int) readTiffImage(String path) {
  try {
    final r = readTiffFile(path);
    return (r.image, r.bitsPerSample);
  } catch (_) {
    final d = img.decodeTiff(File(path).readAsBytesSync());
    if (d == null) throw Exception('无法解码 TIFF');
    return (d, d.bitsPerChannel);
  }
}

Future<ui.Image> _fromRgba(Uint8List px, int w, int h) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(px);
  final desc = ui.ImageDescriptor.raw(buffer, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
  final codec = await desc.instantiateCodec();
  final frame = await codec.getNextFrame();
  desc.dispose();
  buffer.dispose();
  return frame.image;
}

Future<DecodedTiff> decodeTiffFile(String path, {int maxSide = 8192}) async {
  final raw = await Isolate.run(() => _decode((path, maxSide)));
  final image = await _fromRgba(raw.pixels.materialize().asUint8List(), raw.w, raw.h);
  final thumb = await _fromRgba(raw.thumb.materialize().asUint8List(), raw.tw, raw.th);
  return DecodedTiff(image, thumb, raw.ow, raw.oh, raw.bits);
}
