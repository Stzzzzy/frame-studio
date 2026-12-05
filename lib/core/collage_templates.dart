import 'dart:ui';

import 'layout_spec.dart';

/// 拼图模板：cols×rows 个格子，每格固定宽高比。
/// 整个拼图的比例 = (cols×格宽) : (rows×格高)，例如三张 XPan 纵向堆叠 = 65 : 72。
class CollageTemplate {
  const CollageTemplate(this.label, this.cols, this.rows, this.cellW, this.cellH);

  final String label;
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
  CollageTemplate('三张 XPan 纵向', 1, 3, 65, 24),
  CollageTemplate('两张 XPan 纵向', 1, 2, 65, 24),
  CollageTemplate('九宫格 1:1', 3, 3, 1, 1),
  CollageTemplate('四宫格 1:1', 2, 2, 1, 1),
  CollageTemplate('两张 3:4 左右', 2, 1, 3, 4),
  CollageTemplate('三张 3:4 横排', 3, 1, 3, 4),
  CollageTemplate('两张 3:2 纵向', 1, 2, 3, 2),
];
