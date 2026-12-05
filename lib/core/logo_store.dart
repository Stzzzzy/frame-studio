import 'dart:io';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';

import 'brand_style.dart';

/// 用户自己导入的品牌 Logo 图片（PNG 透明底效果最好），保存在本机应用数据目录。
/// 软件本身不附带任何商标图片。
class LogoStore {
  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}logos');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static String _file(String brandKey, bool film) => '${film ? 'film_' : ''}$brandKey.png';

  /// 读取全部已导入的 Logo，键为 [logoKey]。
  static Future<Map<String, ui.Image>> loadAll() async {
    final out = <String, ui.Image>{};
    final dir = await _dir();
    for (final f in dir.listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      if (!name.endsWith('.png')) continue;
      final film = name.startsWith('film_');
      final key = name.replaceFirst('film_', '').replaceAll('.png', '');
      try {
        final codec = await ui.instantiateImageCodec(await f.readAsBytes());
        out[logoKey(key, film: film)] = (await codec.getNextFrame()).image;
      } catch (_) {}
    }
    return out;
  }

  /// 导入：把用户选的图片转成 PNG 存起来。
  static Future<ui.Image> import(String brandKey, bool film, String sourcePath) async {
    final codec = await ui.instantiateImageCodec(await File(sourcePath).readAsBytes());
    final img = (await codec.getNextFrame()).image;
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = await _dir();
    await File('${dir.path}${Platform.pathSeparator}${_file(brandKey, film)}').writeAsBytes(png!.buffer.asUint8List());
    return img;
  }

  static Future<void> remove(String brandKey, bool film) async {
    final f = File('${(await _dir()).path}${Platform.pathSeparator}${_file(brandKey, film)}');
    if (f.existsSync()) await f.delete();
  }
}
