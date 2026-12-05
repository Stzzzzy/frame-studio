import 'dart:ui';

/// 品牌文字样式：用开源字体模拟各品牌的字标风格（不是官方商标）。
/// 用户可以在“品牌 Logo”里导入自己的商标图片，导入后优先显示图片。
class BrandStyle {
  const BrandStyle(
    this.key,
    this.display, {
    this.font = 'Montserrat',
    this.weight = 700,
    this.width = 100,
    this.spacing = 0.08,
    this.upper = true,
    this.italic = false,
    this.skew = 0,
    this.color,
    this.aliases = const [],
  });

  /// 内部标识（也是 Logo 文件名）。
  final String key;

  /// 显示的品牌文字。
  final String display;
  final String font;
  final double weight;

  /// 字宽（可变字体的 wdth 轴，100 为正常，越大越宽）。
  final double width;

  /// 字间距（字号的倍数）。
  final double spacing;
  final bool upper;
  final bool italic;

  /// 手动倾斜（字体本身没有斜体时用），0.2 约等于 11°。
  final double skew;

  /// 品牌色；为空时用印框文字颜色。
  final Color? color;

  /// 识别用的别名（小写）。
  final List<String> aliases;

  String get text => upper ? display.toUpperCase() : display;

  bool matches(String s) {
    final l = s.toLowerCase();
    return l.contains(key) || aliases.any(l.contains);
  }
}

/// 相机 / 镜头品牌。
const cameraBrands = <BrandStyle>[
  // Sony 字标是宽体、低对比的衬线字：用 Roboto Serif 加宽加粗近似。
  BrandStyle('sony', 'Sony', font: 'RobotoSerif', weight: 720, width: 150, spacing: 0.1),
  // Hasselblad 字标是斜体、带收笔粗细变化、字距很大的大写：用 Marcellus 倾斜加粗近似。
  BrandStyle('hasselblad', 'Hasselblad', font: 'Marcellus', weight: 700, spacing: 0.34, skew: 0.22),
  BrandStyle('leica', 'Leica', font: 'Oswald', weight: 600, upper: false, spacing: 0.02, color: Color(0xFFE20612)),
  BrandStyle('fujifilm', 'Fujifilm', weight: 800, spacing: 0.04, aliases: ['fuji']),
  BrandStyle('nikon', 'Nikon', weight: 800, italic: true, spacing: 0.02),
  BrandStyle('canon', 'Canon', font: 'Oswald', weight: 700, upper: false, spacing: 0.02, color: Color(0xFFCC0000)),
  BrandStyle('ricoh', 'Ricoh', weight: 800, spacing: 0.1, aliases: ['pentax ricoh']),
  BrandStyle('pentax', 'Pentax', weight: 700, spacing: 0.12),
  BrandStyle('olympus', 'Olympus', weight: 700, spacing: 0.1, aliases: ['om digital', 'om system']),
  BrandStyle('panasonic', 'Lumix', weight: 800, spacing: 0.08, aliases: ['lumix']),
  BrandStyle('sigma', 'Sigma', weight: 600, spacing: 0.18),
  BrandStyle('zeiss', 'Zeiss', weight: 600, spacing: 0.14, aliases: ['contax']),
  BrandStyle('mamiya', 'Mamiya', weight: 700, spacing: 0.1),
  BrandStyle('minolta', 'Minolta', weight: 700, spacing: 0.1),
  BrandStyle('yashica', 'Yashica', weight: 700, spacing: 0.1),
  BrandStyle('rollei', 'Rollei', font: 'Oswald', weight: 500, upper: false, spacing: 0.04),
  BrandStyle('voigtlander', 'Voigtländer', font: 'Oswald', weight: 500, upper: false, spacing: 0.02, aliases: ['voigtländer']),
  BrandStyle('apple', 'iPhone', weight: 600, upper: false, spacing: 0, aliases: ['iphone']),
  BrandStyle('dji', 'DJI', weight: 800, spacing: 0.06),
];

/// 胶卷品牌：Oswald 窄体大写 + 品牌色。
const filmBrands = <BrandStyle>[
  BrandStyle('kodak', 'Kodak', font: 'Oswald', weight: 700, spacing: 0.12, color: Color(0xFFE8A317)),
  BrandStyle('fujifilm', 'Fujifilm', font: 'Oswald', weight: 700, spacing: 0.1, color: Color(0xFF1D9A5B), aliases: ['fuji']),
  BrandStyle('ilford', 'Ilford', font: 'Oswald', weight: 700, spacing: 0.14),
  BrandStyle('cinestill', 'CineStill', font: 'Oswald', weight: 700, spacing: 0.1, color: Color(0xFFD7263D)),
  BrandStyle('lomography', 'Lomography', font: 'Oswald', weight: 700, spacing: 0.08, color: Color(0xFFD7263D), aliases: ['lomo']),
  BrandStyle('agfa', 'Agfa', font: 'Oswald', weight: 700, spacing: 0.12, color: Color(0xFFE2001A)),
  BrandStyle('foma', 'Foma', font: 'Oswald', weight: 700, spacing: 0.12),
  BrandStyle('harman', 'Harman', font: 'Oswald', weight: 700, spacing: 0.12, color: Color(0xFF8E3B8E)),
];

BrandStyle? brandOf(String text, List<BrandStyle> list) {
  if (text.trim().isEmpty) return null;
  for (final b in list) {
    if (b.matches(text)) return b;
  }
  return null;
}

/// 把“SONY ILCE-7CM2”拆成品牌和型号；型号里重复的品牌名去掉。
({BrandStyle? brand, String rest}) splitBrand(String text, List<BrandStyle> list) {
  final b = brandOf(text, list);
  if (b == null) return (brand: null, rest: text.trim());
  var rest = text;
  for (final name in [b.key, b.display.toLowerCase(), ...b.aliases]) {
    rest = rest.replaceAll(RegExp(RegExp.escape(name), caseSensitive: false), '');
  }
  rest = rest.replaceAll(RegExp(r'^[\s\-·,]+|[\s\-·,]+$'), '').replaceAll(RegExp(r'\s+'), ' ');
  return (brand: b, rest: rest);
}

/// 印框文字用的 Logo 图片键名（放在 images 里）。
String logoKey(String brandKey, {bool film = false}) => film ? 'logo:film:$brandKey' : 'logo:$brandKey';
