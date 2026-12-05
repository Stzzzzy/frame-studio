import 'dart:ui';

import 'layout_spec.dart';

/// 拼图模板：cols×rows 个格子，每格固定宽高比。
/// 整个拼图的比例 = (cols×格宽) : (rows×格高)，例如三张 XPan 纵向堆叠 = 65 : 72。
class CollageTemplate {
  const CollageTemplate(this.label, this.cols, this.rows, this.cellW, this.cellH, {this.category = ''});

  final String label;

  /// 分类：XPan 宽幅 / 宫格 / 并排。
  final String category;
  final int cols;
  final int rows;
  final double cellW;
  final double cellH;

  int get count => cols * rows;

  /// 拼图内容区域的宽高比（不含间距和印框）。
  double get aspect => (cols * cellW) / (rows * cellH);

  /// 归一化槽位。间距 [gap] 按内容区短边比例计，保证每格都保持 cellW:cellH。
  List<Slot> slots({double gap = 0.01}) {
    final totalW = cols * cellW, totalH = rows * cellH;
    final short = totalW < totalH ? totalW : totalH;
    final g = gap * short;
    final w = totalW + g * (cols - 1), h = totalH + g * (rows - 1);
    return [
      for (var r = 0; r < rows; r++)
        for (var c = 0; c < cols; c++)
          Slot(rect: Rect.fromLTWH(c * (cellW + g) / w, r * (cellH + g) / h, cellW / w, cellH / h)),
    ];
  }

  /// 含间距后的实际比例。
  double aspectWithGap(double gap) {
    final totalW = cols * cellW, totalH = rows * cellH;
    final g = gap * (totalW < totalH ? totalW : totalH);
    return (totalW + g * (cols - 1)) / (totalH + g * (rows - 1));
  }
}

const collageTemplates = <CollageTemplate>[
  CollageTemplate('单张', 1, 1, 1, 1),
  CollageTemplate('两张 XPan 纵向', 1, 2, 65, 24, category: 'XPan 宽幅'),
  CollageTemplate('三张 XPan 纵向', 1, 3, 65, 24, category: 'XPan 宽幅'),
  CollageTemplate('四张 XPan 纵向', 1, 4, 65, 24, category: 'XPan 宽幅'),
  CollageTemplate('五张 XPan 纵向', 1, 5, 65, 24, category: 'XPan 宽幅'),
  CollageTemplate('四宫格 1:1', 2, 2, 1, 1, category: '宫格'),
  CollageTemplate('九宫格 1:1', 3, 3, 1, 1, category: '宫格'),
  CollageTemplate('两张 3:4 左右', 2, 1, 3, 4, category: '并排'),
  CollageTemplate('三张 3:4 横排', 3, 1, 3, 4, category: '并排'),
  CollageTemplate('两张 3:2 纵向', 1, 2, 3, 2, category: '并排'),
];

/// 推荐组合：拼图模板 + 平台比例 + 印框，一键套用。
/// 拼图整体比例和画布比例不同时，拼图居中，多出的地方用边框颜色留白。
class CollageRecipe {
  const CollageRecipe(this.label, this.templateLabel, this.aspectGroup, this.aspectLabel, {this.note});

  final String label;
  final String templateLabel;
  final String aspectGroup;
  final String aspectLabel;
  final String? note;

  CollageTemplate get template => collageTemplates.firstWhere((t) => t.label == templateLabel);
}

/// XPan 65:24 每条高约为宽的 0.37：
/// - 9:16 画布：4 条拼起来约 65:96（0.68），宽度占满，上下留白；5 条（0.54）会比画布还窄长，所以推荐 4 条。
/// - 3:4 画布：3 条（0.90）宽度占满上下留白较多；4 条（0.68）高度占满左右留白，两种都推荐。
/// - 4:5 画布：3 条最合适。
const collageRecipes = <CollageRecipe>[
  CollageRecipe('5 张 XPan → 小红书全屏 9:16', '五张 XPan 纵向', '小红书', '全屏图 9:16', note: '几乎正好铺满，左右少量留白'),
  CollageRecipe('4 张 XPan → 小红书全屏 9:16', '四张 XPan 纵向', '小红书', '全屏图 9:16', note: '宽度占满，上下留白'),
  CollageRecipe('3 张 XPan → 小红书 3:4', '三张 XPan 纵向', '小红书', '笔记竖图 3:4', note: '宽度占满，上下留白'),
  CollageRecipe('4 张 XPan → 小红书 3:4', '四张 XPan 纵向', '小红书', '笔记竖图 3:4', note: '高度占满，左右留白'),
  CollageRecipe('3 张 XPan → Instagram 4:5', '三张 XPan 纵向', 'Instagram', '帖子竖图 4:5', note: '宽度占满，上下少量留白'),
  CollageRecipe('2 张 XPan → Instagram 4:5', '两张 XPan 纵向', 'Instagram', '帖子竖图 4:5', note: '上下留白较多，适合加参数文字'),
  CollageRecipe('九宫格 → 朋友圈 1:1', '九宫格 1:1', '微信', '朋友圈方图 1:1'),
  CollageRecipe('两张 3:4 → 小红书横图 4:3', '两张 3:4 左右', '小红书', '横图 4:3'),
];

const templateCategories = ['XPan 宽幅', '宫格', '并排'];

/// 原比例拼接：每张照片保持自己的比例，不裁切，纵向或横向排成一列。
/// 返回归一化槽位和整体宽高比。
({List<Rect> rects, double aspect}) stackLayout(List<double> aspects, {required bool vertical, double gap = 0}) {
  if (aspects.isEmpty) return (rects: const [], aspect: 1);
  if (vertical) {
    // 宽度统一为 1，高度 = 1 / 比例。
    final hs = aspects.map((a) => 1 / a).toList();
    final total = hs.fold<double>(0, (a, b) => a + b) + gap * (hs.length - 1);
    var y = 0.0;
    final rects = <Rect>[];
    for (final h in hs) {
      rects.add(Rect.fromLTWH(0, y / total, 1, h / total));
      y += h + gap;
    }
    return (rects: rects, aspect: 1 / total);
  } else {
    final ws = aspects;
    final total = ws.fold<double>(0, (a, b) => a + b) + gap * (ws.length - 1);
    var x = 0.0;
    final rects = <Rect>[];
    for (final w in ws) {
      rects.add(Rect.fromLTWH(x / total, 0, w / total, 1));
      x += w + gap;
    }
    return (rects: rects, aspect: total);
  }
}
