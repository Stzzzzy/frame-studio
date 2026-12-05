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

  static Future<String?> outputDir() async => (await SharedPreferences.getInstance()).getString(_outDir);

  static Future<void> setOutputDir(String dir) async =>
      (await SharedPreferences.getInstance()).setString(_outDir, dir);

  static Future<Set<String>> fields() async {
    final list = (await SharedPreferences.getInstance()).getStringList(_fields);
    return list == null ? {...ShotInfo.allFields} : list.toSet();
  }

  static Future<void> setFields(Set<String> f) async =>
      (await SharedPreferences.getInstance()).setStringList(_fields, f.toList());
}
