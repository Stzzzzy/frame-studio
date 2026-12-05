import 'dart:typed_data';

import 'package:exif/exif.dart';

/// 从照片 EXIF 生成相机参数水印文字。
Future<String?> captionFromExif(Uint8List bytes) async {
  final tags = await readExifFromBytes(bytes);
  if (tags.isEmpty) return null;
  String? t(String key) => tags[key]?.printable.trim();

  final model = t('Image Model');
  final focal = t('EXIF FocalLength');
  final fNumber = t('EXIF FNumber');
  final exposure = t('EXIF ExposureTime');
  final iso = t('EXIF ISOSpeedRatings');

  final params = [
    if (focal != null) '${_num(focal)}mm',
    if (fNumber != null) 'f/${_num(fNumber)}',
    if (exposure != null) '${exposure}s',
    if (iso != null) 'ISO$iso',
  ].join(' ');
  return [if (model != null) model, if (params.isNotEmpty) params].join(' · ');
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
