import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 自己实现的 TIFF 读取器，专门处理 Photoshop / Lightroom / 扫描仪常见的写法：
///  - 16 位 + LZW/ZIP 压缩 + 水平差分预测器（Predictor 2）。image 包对 16 位只按字节做差分、
///    对 ZIP 完全不还原预测器，结果就是“马赛克/花屏”。
///  - 32 位浮点 + 浮点预测器（Predictor 3）
///  - 分块（tile）/分条（strip）、平面排列（planar 1/2）、带透明通道、BigTIFF
///  - 不把整个文件读进内存：按块从磁盘读，1 GB 的图也只占输出那一份内存。
/// 不支持的写法（JPEG 压缩、CMYK、调色板、1 位等）抛 [UnsupportedError]，由调用方退回 image 包。
class TiffReadResult {
  TiffReadResult(this.image, this.bitsPerSample);
  final img.Image image;
  final int bitsPerSample;
}

abstract class _Source {
  Uint8List read(int offset, int length);
  void close() {}
}

class _BytesSource extends _Source {
  _BytesSource(this.bytes);
  final Uint8List bytes;
  @override
  Uint8List read(int offset, int length) {
    final end = math.min(bytes.length, offset + length);
    if (offset >= end) return Uint8List(0);
    return Uint8List.sublistView(bytes, offset, end);
  }
}

class _FileSource extends _Source {
  _FileSource(String path) : raf = File(path).openSync();
  final RandomAccessFile raf;
  @override
  Uint8List read(int offset, int length) {
    raf.setPositionSync(offset);
    return raf.readSync(length);
  }

  @override
  void close() => raf.closeSync();
}

TiffReadResult readTiffFile(String path) {
  final src = _FileSource(path);
  try {
    return _read(src);
  } finally {
    src.close();
  }
}

TiffReadResult readTiffBytes(Uint8List bytes) => _read(_BytesSource(bytes));

class _Entry {
  _Entry(this.type, this.count, this.valueOffset, this.inline);
  final int type, count, valueOffset;
  final Uint8List? inline;
}

int _typeSize(int t) => switch (t) {
      1 || 2 || 6 || 7 => 1,
      3 || 8 => 2,
      4 || 9 || 11 || 13 => 4,
      5 || 10 || 12 || 16 || 17 || 18 => 8,
      _ => 1,
    };

TiffReadResult _read(_Source s) {
  final head = s.read(0, 16);
  if (head.length < 8) throw const FormatException('不是 TIFF');
  final Endian e;
  if (head[0] == 0x49 && head[1] == 0x49) {
    e = Endian.little;
  } else if (head[0] == 0x4D && head[1] == 0x4D) {
    e = Endian.big;
  } else {
    throw const FormatException('不是 TIFF');
  }
  final hb = ByteData.sublistView(head);
  final magic = hb.getUint16(2, e);
  final big = magic == 43;
  if (magic != 42 && !big) throw const FormatException('不是 TIFF');
  final ifdOffset = big ? hb.getUint64(8, e) : hb.getUint32(4, e);

  // ---- 读第一个 IFD（Photoshop 把合并后的图放在这里；图层数据在私有标签里，忽略） ----
  final cntBytes = s.read(ifdOffset, big ? 8 : 2);
  final cb = ByteData.sublistView(cntBytes);
  final n = big ? cb.getUint64(0, e) : cb.getUint16(0, e);
  final entSize = big ? 20 : 12;
  final ents = s.read(ifdOffset + (big ? 8 : 2), n * entSize);
  final eb = ByteData.sublistView(ents);
  final tags = <int, _Entry>{};
  for (var i = 0; i < n; i++) {
    final o = i * entSize;
    final tag = eb.getUint16(o, e);
    final type = eb.getUint16(o + 2, e);
    final count = big ? eb.getUint64(o + 4, e) : eb.getUint32(o + 4, e);
    final size = _typeSize(type) * count;
    final valPos = o + (big ? 12 : 8);
    final inlineCap = big ? 8 : 4;
    if (size <= inlineCap) {
      tags[tag] = _Entry(type, count, 0, Uint8List.fromList(ents.sublist(valPos, valPos + inlineCap)));
    } else {
      final off = big ? eb.getUint64(valPos, e) : eb.getUint32(valPos, e);
      tags[tag] = _Entry(type, count, off, null);
    }
  }

  List<int> values(int tag) {
    final t = tags[tag];
    if (t == null) return const [];
    final sz = _typeSize(t.type);
    final data = t.inline ?? s.read(t.valueOffset, sz * t.count);
    final bd = ByteData.sublistView(data);
    return List<int>.generate(t.count, (i) {
      final o = i * sz;
      return switch (t.type) {
        1 || 2 || 7 => bd.getUint8(o),
        6 => bd.getInt8(o),
        3 => bd.getUint16(o, e),
        8 => bd.getInt16(o, e),
        4 || 13 => bd.getUint32(o, e),
        9 => bd.getInt32(o, e),
        16 || 18 => bd.getUint64(o, e),
        17 => bd.getInt64(o, e),
        _ => 0,
      };
    });
  }

  int one(int tag, int def) {
    final v = values(tag);
    return v.isEmpty ? def : v.first;
  }

  final width = one(256, 0), height = one(257, 0);
  if (width <= 0 || height <= 0) throw const FormatException('TIFF 尺寸无效');
  final bpsList = values(258);
  final bps = bpsList.isEmpty ? 1 : bpsList.first;
  if (bpsList.any((b) => b != bps)) throw UnsupportedError('各通道位深不同');
  final compression = one(259, 1);
  final photometric = one(262, 2);
  final spp = one(277, 1);
  final planar = one(284, 1);
  final predictor = one(317, 1);
  final sampleFormat = one(339, 1);
  final extra = values(338);
  final orientation = one(274, 1);

  if (!const {8, 16, 32}.contains(bps) && !(bps == 64 && sampleFormat == 3)) {
    throw UnsupportedError('位深 $bps');
  }
  if (sampleFormat != 1 && sampleFormat != 3) throw UnsupportedError('有符号整数');
  if (!const {1, 5, 8, 32946, 32773}.contains(compression)) {
    throw UnsupportedError('压缩方式 $compression');
  }
  if (photometric != 0 && photometric != 1 && photometric != 2) {
    throw UnsupportedError('颜色模式 $photometric');
  }
  final colorCh = photometric == 2 ? 3 : 1;
  if (spp < colorCh) throw UnsupportedError('通道数 $spp');
  // 透明通道：ExtraSamples 第一个是 1（预乘）或 2（非预乘）才当作 alpha，其余额外通道（专色等）忽略。
  final hasAlpha = spp > colorCh && extra.isNotEmpty && (extra.first == 1 || extra.first == 2);
  final isFloat = sampleFormat == 3;
  final outBits = (bps == 8 && !isFloat) ? 8 : 16;
  final outCh = hasAlpha ? 4 : 3;
  final outMax = outBits == 8 ? 255 : 65535;

  final tiled = tags.containsKey(322);
  final int cw, ch;
  final List<int> offsets, counts;
  if (tiled) {
    cw = one(322, width);
    ch = one(323, height);
    offsets = values(324);
    counts = values(325);
  } else {
    cw = width;
    final rps = one(278, height);
    ch = rps <= 0 || rps > height ? height : rps;
    offsets = values(273);
    counts = values(279);
  }
  if (offsets.isEmpty) throw const FormatException('TIFF 没有图像数据');
  final across = (width + cw - 1) ~/ cw;
  final down = (height + ch - 1) ~/ ch;
  final perPlane = across * down;
  final planes = planar == 2 ? spp : 1;
  final chunkSpp = planar == 2 ? 1 : spp;
  final bytesPerSample = bps ~/ 8;

  final image = img.Image(
    width: width,
    height: height,
    format: outBits == 8 ? img.Format.uint8 : img.Format.uint16,
    numChannels: outCh,
  );
  final out8 = outBits == 8 ? image.data!.buffer.asUint8List() : null;
  final out16 = outBits == 16 ? image.data!.buffer.asUint16List() : null;
  if (!hasAlpha) {
    // 没有透明通道时 numChannels = 3，不用填 alpha。
  }

  // 源通道 → 输出通道
  final srcOf = List<int>.generate(outCh, (c) => c < 3 ? (colorCh == 1 ? 0 : c) : colorCh);
  final rowVals = Float64List(cw * chunkSpp); // 浮点
  final rowInts = Int64List(cw * chunkSpp); // 整数

  for (var plane = 0; plane < planes; plane++) {
    for (var cy = 0; cy < down; cy++) {
      for (var cx = 0; cx < across; cx++) {
        final idx = plane * perPlane + cy * across + cx;
        if (idx >= offsets.length) continue;
        final x0 = cx * cw, y0 = cy * ch;
        final rows = tiled ? ch : math.min(ch, height - y0);
        final rowBytes = cw * chunkSpp * bytesPerSample;
        final expected = rowBytes * rows;
        final rawLen = idx < counts.length && counts[idx] > 0 ? counts[idx] : expected;
        final raw = s.read(offsets[idx], rawLen);
        final Uint8List data = switch (compression) {
          1 => raw,
          5 => lzwDecode(raw, expected),
          8 || 32946 => _inflate(raw),
          32773 => _packBits(raw, expected),
          _ => throw UnsupportedError('压缩方式 $compression'),
        };
        final bd = ByteData.sublistView(data);
        final tmp = predictor == 3 ? Uint8List(rowBytes) : null;

        for (var r = 0; r < rows; r++) {
          final y = y0 + r;
          if (y >= height) break;
          final rowStart = r * rowBytes;
          if (rowStart + rowBytes > data.length) break; // 数据不完整：剩下保持黑色
          final len = cw * chunkSpp;

          if (isFloat) {
            if (predictor == 3) {
              // 浮点预测器：先按字节累加（步长 = 每像素通道数），再把“按字节平面”排列还原成大端浮点。
              for (var i = 0; i < rowBytes; i++) {
                tmp![i] = data[rowStart + i];
              }
              for (var i = chunkSpp; i < rowBytes; i++) {
                tmp![i] = (tmp[i] + tmp[i - chunkSpp]) & 0xFF;
              }
              final fb = ByteData(bytesPerSample);
              for (var i = 0; i < len; i++) {
                for (var b = 0; b < bytesPerSample; b++) {
                  fb.setUint8(b, tmp![b * len + i]);
                }
                rowVals[i] = _readFloat(fb, 0, bps, Endian.big);
              }
            } else {
              for (var i = 0; i < len; i++) {
                rowVals[i] = _readFloat(bd, rowStart + i * bytesPerSample, bps, e);
              }
              if (predictor == 2) {
                for (var i = chunkSpp; i < len; i++) {
                  rowVals[i] += rowVals[i - chunkSpp];
                }
              }
            }
          } else {
            if (bps == 8) {
              for (var i = 0; i < len; i++) {
                rowInts[i] = data[rowStart + i];
              }
            } else if (bps == 16) {
              for (var i = 0; i < len; i++) {
                rowInts[i] = bd.getUint16(rowStart + i * 2, e);
              }
            } else {
              for (var i = 0; i < len; i++) {
                rowInts[i] = bd.getUint32(rowStart + i * 4, e);
              }
            }
            if (predictor == 2) {
              // 水平差分要按“样本”累加（16 位就是 16 位整数相加），不是按字节。
              final mask = bps == 8 ? 0xFF : (bps == 16 ? 0xFFFF : 0xFFFFFFFF);
              for (var i = chunkSpp; i < len; i++) {
                rowInts[i] = (rowInts[i] + rowInts[i - chunkSpp]) & mask;
              }
            }
          }

          // 写到输出
          final xEnd = math.min(cw, width - x0);
          for (var oc = 0; oc < outCh; oc++) {
            final sc = srcOf[oc];
            if (planar == 2 && sc != plane) continue;
            final within = planar == 2 ? 0 : sc;
            final invert = photometric == 0 && oc < 3;
            var o = (y * width + x0) * outCh + oc;
            for (var x = 0; x < xEnd; x++, o += outCh) {
              final i = x * chunkSpp + within;
              int v;
              if (isFloat) {
                final f = rowVals[i];
                v = f.isNaN ? 0 : (f.clamp(0.0, 1.0) * outMax).round();
              } else if (bps == 32) {
                v = rowInts[i] >> 16;
              } else {
                v = rowInts[i];
              }
              if (invert) v = outMax - v;
              if (out16 != null) {
                out16[o] = v;
              } else {
                out8![o] = v;
              }
            }
          }
        }
      }
    }
  }

  if (orientation >= 2 && orientation <= 8) image.exif.imageIfd.orientation = orientation;
  return TiffReadResult(image, isFloat ? 32 : bps);
}

double _readFloat(ByteData bd, int o, int bps, Endian e) => switch (bps) {
      16 => _half(bd.getUint16(o, e)),
      32 => bd.getFloat32(o, e),
      _ => bd.getFloat64(o, e),
    };

double _half(int h) {
  final s = (h & 0x8000) != 0 ? -1.0 : 1.0;
  final ex = (h >> 10) & 0x1F;
  final m = h & 0x3FF;
  if (ex == 0) return s * m * math.pow(2, -24);
  if (ex == 31) return m == 0 ? s * double.infinity : double.nan;
  return s * (1 + m / 1024) * math.pow(2, ex - 15);
}

Uint8List _inflate(Uint8List raw) => Uint8List.fromList(zlib.decode(raw));

Uint8List _packBits(Uint8List src, int expected) {
  final out = Uint8List(expected);
  var i = 0, o = 0;
  while (i < src.length && o < expected) {
    final n = src[i++];
    if (n < 128) {
      for (var k = 0; k <= n && i < src.length && o < expected; k++) {
        out[o++] = src[i++];
      }
    } else if (n > 128) {
      if (i >= src.length) break;
      final b = src[i++];
      for (var k = 0; k < 257 - n && o < expected; k++) {
        out[o++] = b;
      }
    }
  }
  return out;
}

/// TIFF 版 LZW（高位在前，提前一码换位宽）。
Uint8List lzwDecode(Uint8List src, int expected) {
  final out = Uint8List(expected);
  final prefix = Int32List(4096);
  final suffix = Uint8List(4096);
  final first = Uint8List(4096);
  final length = Int32List(4096);
  for (var i = 0; i < 256; i++) {
    suffix[i] = i;
    first[i] = i;
    length[i] = 1;
    prefix[i] = -1;
  }
  var bitBuf = 0, bitCnt = 0, pos = 0;
  var nbits = 9, next = 258, old = -1, op = 0;

  int readCode() {
    while (bitCnt < nbits) {
      if (pos >= src.length) return -1;
      bitBuf = ((bitBuf << 8) | src[pos++]) & 0xFFFFFF;
      bitCnt += 8;
    }
    bitCnt -= nbits;
    return (bitBuf >> bitCnt) & ((1 << nbits) - 1);
  }

  void emit(int code) {
    final len = length[code];
    var p = code;
    for (var k = len - 1; k >= 0; k--) {
      final at = op + k;
      if (at < expected) out[at] = suffix[p];
      p = prefix[p];
    }
    op += len;
  }

  while (op < expected) {
    var code = readCode();
    if (code < 0 || code == 257) break;
    if (code == 256) {
      nbits = 9;
      next = 258;
      code = readCode();
      if (code < 0 || code == 257) break;
      if (code > 255) break; // 损坏
      emit(code);
      old = code;
      continue;
    }
    if (old < 0) {
      if (code > 255) break;
      emit(code);
      old = code;
      continue;
    }
    if (code < next) {
      if (next < 4096) {
        prefix[next] = old;
        suffix[next] = first[code];
        first[next] = first[old];
        length[next] = length[old] + 1;
        next++;
      }
      emit(code);
    } else if (code == next && next < 4096) {
      prefix[next] = old;
      suffix[next] = first[old];
      first[next] = first[old];
      length[next] = length[old] + 1;
      next++;
      emit(code);
    } else {
      break; // 损坏的码
    }
    if (next >= (1 << nbits) - 1 && nbits < 12) nbits++;
    old = code;
  }
  return out;
}
