import 'dart:ui' as ui;

import 'big_image.dart';
import 'shot_info.dart';

/// 候选区里的一张照片。每张有自己的拍摄参数和“是否印参数”开关。
class PhotoItem {
  PhotoItem({
    required this.path,
    required this.image,
    required this.thumb,
    this.info = const ShotInfo(),
    this.hasExif = false,
    int? origWidth,
    int? origHeight,
  })  : origWidth = origWidth ?? image.width,
        origHeight = origHeight ?? image.height;

  /// 原图真实尺寸。超大图的 [image] 是缩小版预览，切图导出时会回到原文件按原尺寸切。
  final int origWidth, origHeight;

  /// [image] 比原图小（工作尺寸），导出时要回原文件读原图。
  bool get downscaled => origWidth != image.width;

  /// 原图超过显卡上限：印框/拼图用长边 8192 的版本，切图走 CPU 按原文件切。
  bool get beyondGpu => needsPreviewDownscale(origWidth, origHeight);

  /// 是否是磁盘上的原文件（切图/裁切产生的图片只在内存里）。
  bool get isFile => !path.startsWith('memory/');

  final String path;
  /// 原图像素（超大图为缩小版，见 [downscaled]）。
  final ui.Image image;

  /// 缩略图（候选区显示用）。
  final ui.Image thumb;
  ShotInfo info;

  /// 是否读到了 EXIF（没有的多半是胶片扫描件）。
  final bool hasExif;

  /// 是否在这张照片上印参数。
  bool printInfo = true;

  /// 是否选用（参与拼图/批量导出）。
  bool selected = true;

  String get name {
    final parts = path.split(RegExp(r'[\\/]'));
    return parts.last;
  }

  String get baseName {
    final n = name;
    final dot = n.lastIndexOf('.');
    return dot > 0 ? n.substring(0, dot) : n;
  }
}
