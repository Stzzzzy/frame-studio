import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 错误日志：写到 应用数据目录\logs\frame_studio.log，方便排查（不用瞎猜）。
class AppLog {
  static String? _path;

  /// 日志文件的完整路径。
  static Future<String> path() async {
    if (_path != null) return _path!;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}logs');
    await dir.create(recursive: true);
    return _path = '${dir.path}${Platform.pathSeparator}frame_studio.log';
  }

  /// 记一条错误，返回日志文件路径（写日志本身失败时返回 null，不影响程序）。
  static Future<String?> error(String context, Object error, [StackTrace? stack]) async {
    try {
      final p = await path();
      final f = File(p);
      // 日志超过 2 MB 时从头写，避免无限变大。
      final mode = f.existsSync() && f.lengthSync() > 2 * 1024 * 1024 ? FileMode.write : FileMode.append;
      await f.writeAsString(
        '[${DateTime.now().toIso8601String()}] $context\n$error\n${stack ?? ''}\n\n',
        mode: mode,
        flush: true,
      );
      return p;
    } catch (_) {
      return null;
    }
  }
}
