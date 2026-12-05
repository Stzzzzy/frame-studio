import 'dart:io';
import 'dart:typed_data';

import 'package:exif/exif.dart';

import 'shot_info.dart';

/// 从照片 EXIF 读取拍摄参数；没有 EXIF（例如胶片扫描件）时返回 null。
Future<ShotInfo?> shotInfoFromExif(Uint8List bytes) async => _fromTags(await readExifFromBytes(bytes));

/// 直接从文件按需读取（不把整个文件读进内存，适合 1 GB 级的 TIFF）。
Future<ShotInfo?> shotInfoFromExifFile(String path) async =>
    _fromTags(await readExifFromFile(File(path), details: false));

ShotInfo? _fromTags(Map<String, IfdTag> tags) {
  if (tags.isEmpty) return null;
  String t(String key) => tags[key]?.printable.trim() ?? '';

  final info = ShotInfo(
    camera: [t('Image Make'), t('Image Model')]
        .where((s) => s.isNotEmpty)
        .join(' ')
        .replaceAllMapped(RegExp(r'^(\S+) \1 ', caseSensitive: false), (m) => '${m[1]} '),
    lens: t('EXIF LensModel'),
    focalLength: _num(t('EXIF FocalLength')),
    aperture: _num(t('EXIF FNumber')),
    shutter: t('EXIF ExposureTime'),
    iso: t('EXIF ISOSpeedRatings'),
    date: t('EXIF DateTimeOriginal').split(' ').first.replaceAll(':', '.'),
  );
  return info.isEmpty ? null : info;
}

/// "18/10" -> "1.8"
String _num(String v) {
  final parts = v.split('/');
  if (parts.length != 2) return v;
  final a = double.tryParse(parts[0]), b = double.tryParse(parts[1]);
  if (a == null || b == null || b == 0) return v;
  final x = a / b;
  return x == x.roundToDouble() ? x.toInt().toString() : x.toStringAsFixed(1);
}
