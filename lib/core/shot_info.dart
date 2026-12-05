import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 一张照片的拍摄参数。数码照片从 EXIF 读取；胶片扫描件没有 EXIF，由用户手动填写或套用预设。
class ShotInfo {
  const ShotInfo({
    this.camera = '',
    this.lens = '',
    this.film = '',
    this.focalLength = '',
    this.aperture = '',
    this.shutter = '',
    this.iso = '',
    this.date = '',
  });

  final String camera; // 机身，如 Leica M6 / SONY ILCE-7CM2
  final String lens; // 镜头，如 Summicron 35mm f/2
  final String film; // 胶卷，如 Kodak Portra 400（数码为空）
  final String focalLength; // 35
  final String aperture; // 8 或 1.8
  final String shutter; // 1/125
  final String iso; // 400
  final String date; // 2026.12.05

  bool get isEmpty =>
      [camera, lens, film, focalLength, aperture, shutter, iso, date].every((s) => s.trim().isEmpty);

  ShotInfo copyWith({
    String? camera,
    String? lens,
    String? film,
    String? focalLength,
    String? aperture,
    String? shutter,
    String? iso,
    String? date,
  }) =>
      ShotInfo(
        camera: camera ?? this.camera,
        lens: lens ?? this.lens,
        film: film ?? this.film,
        focalLength: focalLength ?? this.focalLength,
        aperture: aperture ?? this.aperture,
        shutter: shutter ?? this.shutter,
        iso: iso ?? this.iso,
        date: date ?? this.date,
      );

  /// 可单独开关的字段（印框上显示哪些）。
  static const fieldLabels = <String, String>{
    'camera': '机身',
    'lens': '镜头',
    'film': '胶卷',
    'focalLength': '焦距',
    'aperture': '光圈',
    'shutter': '快门',
    'iso': 'ISO',
    'date': '日期',
  };

  static const allFields = {'camera', 'lens', 'film', 'focalLength', 'aperture', 'shutter', 'iso', 'date'};

  String value(String key, Set<String> fields) =>
      fields.contains(key) ? (toJson()[key] ?? '').trim() : '';

  /// 设备行：机身 · 镜头
  String deviceLine([Set<String> fields = allFields]) =>
      [value('camera', fields), value('lens', fields)].where((s) => s.isNotEmpty).join(' · ');

  /// 参数行：35mm f/8 1/125s ISO400
  String paramLine([Set<String> fields = allFields]) {
    final f = value('focalLength', fields), a = value('aperture', fields), sh = value('shutter', fields);
    final i = value('iso', fields), film = value('film', fields);
    return [
      if (f.isNotEmpty) '${f}mm',
      if (a.isNotEmpty) 'f/$a',
      if (sh.isNotEmpty) '${sh}s',
      // 胶片的 ISO 已体现在胶卷名里时不重复。
      if (i.isNotEmpty && !film.contains(i)) 'ISO$i',
    ].join(' ');
  }

  /// 胶卷 · 日期
  String filmDateLine([Set<String> fields = allFields]) =>
      [value('film', fields), value('date', fields)].where((s) => s.isNotEmpty).join(' · ');

  /// 两行文字：
  ///   Leica M6 · Summicron 35mm f/2
  ///   Kodak Portra 400 · f/8 1/125s · 2026.12.05
  String toCaption([Set<String> fields = allFields]) {
    final line2 = [value('film', fields), paramLine(fields), value('date', fields)]
        .where((s) => s.isNotEmpty)
        .join(' · ');
    return [deviceLine(fields), line2].where((s) => s.isNotEmpty).join('\n');
  }

  Map<String, String> toJson() => {
        'camera': camera,
        'lens': lens,
        'film': film,
        'focalLength': focalLength,
        'aperture': aperture,
        'shutter': shutter,
        'iso': iso,
        'date': date,
      };

  factory ShotInfo.fromJson(Map<String, dynamic> j) => ShotInfo(
        camera: j['camera'] ?? '',
        lens: j['lens'] ?? '',
        film: j['film'] ?? '',
        focalLength: j['focalLength'] ?? '',
        aperture: j['aperture'] ?? '',
        shutter: j['shutter'] ?? '',
        iso: j['iso'] ?? '',
        date: j['date'] ?? '',
      );
}

/// 常用胶卷/相机组合预设，保存在本地。
class ShotPresetStore {
  static const _key = 'shot_presets_v1';

  /// 内置几款常见胶卷，用户可在此基础上保存自己的组合。
  static const builtIn = <String, ShotInfo>{
    'Kodak Portra 400': ShotInfo(film: 'Kodak Portra 400', iso: '400'),
    'Kodak Gold 200': ShotInfo(film: 'Kodak Gold 200', iso: '200'),
    'Kodak Ektar 100': ShotInfo(film: 'Kodak Ektar 100', iso: '100'),
    'Fujifilm C200': ShotInfo(film: 'Fujifilm C200', iso: '200'),
    'Ilford HP5 Plus 400': ShotInfo(film: 'Ilford HP5 Plus 400', iso: '400'),
    'CineStill 800T': ShotInfo(film: 'CineStill 800T', iso: '800'),
  };

  Future<Map<String, ShotInfo>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    final user = raw == null
        ? <String, ShotInfo>{}
        : (jsonDecode(raw) as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, ShotInfo.fromJson(v as Map<String, dynamic>)));
    return {...builtIn, ...user};
  }

  Future<Map<String, ShotInfo>> loadUser() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return {};
    return (jsonDecode(raw) as Map<String, dynamic>)
        .map((k, v) => MapEntry(k, ShotInfo.fromJson(v as Map<String, dynamic>)));
  }

  Future<void> delete(String name) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    final map = jsonDecode(raw) as Map<String, dynamic>..remove(name);
    await prefs.setString(_key, jsonEncode(map));
  }

  Future<void> save(String name, ShotInfo info) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    final map = raw == null ? <String, dynamic>{} : jsonDecode(raw) as Map<String, dynamic>;
    map[name] = info.toJson();
    await prefs.setString(_key, jsonEncode(map));
  }
}
