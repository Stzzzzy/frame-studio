import 'dart:ui';

import 'shot_info.dart';

/// 比例不符时的处理方式。
enum FitMode {
  /// 裁切：铺满画布，超出部分裁掉。
  crop,

  /// 填充：完整保留照片，空白处用背景补齐。
  fill,
}

/// 印框文字的对齐方式。split：左右两侧（参数栏默认）。
enum CaptionAlign { left, center, right, split }

/// 无框时拍摄参数放哪：照片下方留一条白边 / 叠在照片上（下方或上方）。
enum CaptionPlace { below, overlayBottom, overlayTop }

/// 镜头、型号、参数用的字体（品牌名仍用各自的品牌字体）。
const captionFonts = <(String, String)>[
  ('Inter', 'Inter'),
  ('Manrope', 'Manrope'),
  ('IBMPlexSans', 'IBM Plex'),
  ('DMSans', 'DM Sans'),
  ('Montserrat', 'Montserrat'),
];

/// 填充背景。
enum FillBackground { solid, blur }

/// 印框样式。
enum FrameStyle {
  none,

  /// 四边等宽白边。
  even,

  /// 拍立得式：底边加厚。
  polaroid,

  /// 底部相机参数信息栏：左侧机身/镜头，右侧参数/日期，中间分隔线。
  exifBar,

  /// 模糊背景卡片：放大模糊的原图做背景，照片居中带圆角和阴影，参数文字在下方。
  blurCard,
}

/// 一个照片槽位：在画布上的位置（0–1 归一化坐标）以及照片在槽内的平移缩放。
class Slot {
  const Slot({
    required this.rect,
    this.imagePath,
    this.offset = Offset.zero,
    this.scale = 1.0,
    this.focus = Offset.zero,
  });

  final Rect rect;
  final String? imagePath;

  /// 裁切位置（Alignment 坐标，-1..1）：照片比格子大时，决定显示哪一部分。
  final Offset focus;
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
    this.info,
    this.fields = ShotInfo.allFields,
    this.textScale = 1.0,
    this.captionAlign,
    this.captionPlace = CaptionPlace.below,
    this.textColor,
    this.textFont = 'Inter',
    this.captionLines = ShotInfo.defaultLines,
    this.cornerRadius = 0,
    this.blurStrength = 1.0,
  });

  /// 模糊卡片 / 模糊背景的模糊度倍数：1 = 默认，越大越模糊。
  final double blurStrength;

  /// 照片圆角半径，占画布短边的比例；0 = 直角（默认）。
  final double cornerRadius;

  /// 文字排版：每行放哪些字段（顺序即显示顺序）。
  final List<List<String>> captionLines;

  /// 无框时文字位置。
  final CaptionPlace captionPlace;

  /// 文字颜色；为空时按背景自动选黑/白（叠在照片上时为白字带阴影）。
  final Color? textColor;

  /// 镜头 / 型号 / 参数的字体。
  final String textFont;

  /// 文字叠在照片上（无框模式）。
  bool get overlayText => frame == FrameStyle.none && captionPlace != CaptionPlace.below;

  /// 文字大小倍数。
  final double textScale;

  /// 文字对齐；为空时参数栏用左右两侧，其它居中。
  final CaptionAlign? captionAlign;

  CaptionAlign get effectiveAlign =>
      captionAlign ?? (frame == FrameStyle.exifBar ? CaptionAlign.split : CaptionAlign.center);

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

  /// 印在框上的拍摄参数；为空则不印文字。
  final ShotInfo? info;

  /// 显示哪些字段（ShotInfo.fieldLabels 的键）。
  final Set<String> fields;

  bool get hasText => info != null && info!.toCaption(fields).isNotEmpty;

  LayoutSpec copyWith({double? aspect, double? contentAspect, List<Slot>? slots}) => LayoutSpec(
        aspect: aspect ?? this.aspect,
        contentAspect: contentAspect ?? this.contentAspect,
        slots: slots ?? this.slots,
        fitMode: fitMode,
        background: background,
        backgroundColor: backgroundColor,
        frame: frame,
        frameWidth: frameWidth,
        gap: gap,
        info: info,
        fields: fields,
        textScale: textScale,
        captionAlign: captionAlign,
        captionPlace: captionPlace,
        textColor: textColor,
        textFont: textFont,
        captionLines: captionLines,
        cornerRadius: cornerRadius,
        blurStrength: blurStrength,
      );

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
