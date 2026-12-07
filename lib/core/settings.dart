import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'shot_info.dart';

/// 本地保存的偏好：输出文件夹、印框上显示哪些字段。
class AppSettings {
  static const _outDir = 'output_dir';
  static const _fields = 'caption_fields';
  static const _openAfter = 'open_after_export';

  static Future<bool> openAfterExport() async =>
      (await SharedPreferences.getInstance()).getBool(_openAfter) ?? true;

  static Future<void> setOpenAfterExport(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_openAfter, v);

  static const _blur = 'blur_strength';

  /// 模糊卡片 / 模糊背景的模糊度倍数。
  static Future<double> blurStrength() async => (await SharedPreferences.getInstance()).getDouble(_blur) ?? 1.0;

  static Future<void> setBlurStrength(double v) async => (await SharedPreferences.getInstance()).setDouble(_blur, v);

  static const _social = 'export_social';

  /// 导出尺寸：false = 原分辨率 PNG，true = 社交媒体（小文件）JPEG。
  static Future<bool> socialExport() async => (await SharedPreferences.getInstance()).getBool(_social) ?? false;

  static Future<void> setSocialExport(bool v) async => (await SharedPreferences.getInstance()).setBool(_social, v);

  static Future<String?> outputDir() async => (await SharedPreferences.getInstance()).getString(_outDir);

  static Future<void> setOutputDir(String dir) async =>
      (await SharedPreferences.getInstance()).setString(_outDir, dir);

  static const _lines = 'caption_lines_v1';

  /// 拍摄参数排版：每行放哪些字段。
  static Future<List<List<String>>> captionLines() async {
    final raw = (await SharedPreferences.getInstance()).getString(_lines);
    if (raw == null) return ShotInfo.defaultLines;
    try {
      final v = (jsonDecode(raw) as List).map((l) => (l as List).cast<String>().toList()).toList();
      return v.isEmpty ? ShotInfo.defaultLines : v;
    } catch (_) {
      return ShotInfo.defaultLines;
    }
  }

  static Future<void> setCaptionLines(List<List<String>> v) async =>
      (await SharedPreferences.getInstance()).setString(_lines, jsonEncode(v));

  static Future<Set<String>> fields() async {
    final list = (await SharedPreferences.getInstance()).getStringList(_fields);
    return list == null ? {...ShotInfo.allFields} : list.toSet();
  }

  static Future<void> setFields(Set<String> f) async =>
      (await SharedPreferences.getInstance()).setStringList(_fields, f.toList());
}
