import 'dart:ui';

/// 比例不符时的处理方式。
enum FitMode {
  /// 裁切：铺满画布，超出部分裁掉。
  crop,

  /// 填充：完整保留照片，空白处用背景补齐。
  fill,
}

/// 填充背景。
enum FillBackground { solid, blur }

/// 印框样式。
enum FrameStyle {
  none,

  /// 四边等宽白边。
  even,

  /// 拍立得式：底边加厚。
  polaroid,

  /// 底部相机参数信息栏（读取 EXIF）。
  exifBar,
}

/// 一个照片槽位：在画布上的位置（0–1 归一化坐标）以及照片在槽内的平移缩放。
class Slot {
  const Slot({
    required this.rect,
    this.imagePath,
    this.offset = Offset.zero,
    this.scale = 1.0,
  });

  final Rect rect;
  final String? imagePath;
  final Offset offset;
  final double scale;
}

/// “版面配置”：印框、拼图、比例都只是在改写这份纯数据，
/// 渲染器据此统一输出预览和高清成品。可序列化成 JSON 存为模板。
class LayoutSpec {
  const LayoutSpec({
    required this.aspect,
    required this.slots,
    this.contentAspect,
    this.fitMode = FitMode.fill,
    this.background = FillBackground.solid,
    this.backgroundColor = const Color(0xFFFFFFFF),
    this.frame = FrameStyle.none,
    this.frameWidth = 0.04,
    this.gap = 0.01,
    this.caption,
  });

  /// 画布宽高比（平台比例，如 3/4）。
  final double aspect;

  /// 照片/拼图内容区域的宽高比；为空则铺满印框内的区域。
  /// 例如三张 XPan 纵向（65:72）放进小红书 3:4 画布，空白处用背景填充。
  final double? contentAspect;

  final List<Slot> slots;
  final FitMode fitMode;
  final FillBackground background;
  final Color backgroundColor;
  final FrameStyle frame;

  /// 边框宽度，占画布短边的比例。
  final double frameWidth;

  /// 拼图格子间距，占画布短边的比例。
  final double gap;

  /// 信息栏文字（如“SONY A7C II · 35mm f/1.8 1/250s ISO100”）。
  final String? caption;

  /// 生成 cols×rows 的网格拼图槽位。
  static List<Slot> grid(int cols, int rows, {double gap = 0.01}) {
    final w = (1 - gap * (cols - 1)) / cols;
    final h = (1 - gap * (rows - 1)) / rows;
    return [
      for (var r = 0; r < rows; r++)
        for (var c = 0; c < cols; c++)
          Slot(rect: Rect.fromLTWH(c * (w + gap), r * (h + gap), w, h)),
    ];
  }
}
