/// 社交平台常用比例（宽:高）。
class AspectPreset {
  const AspectPreset(this.label, this.width, this.height, {this.exportSize});

  final String label;
  final int width;
  final int height;

  /// 平台推荐导出尺寸（像素），为空则按原图分辨率导出。
  final ({int w, int h})? exportSize;

  double get ratio => width / height;
}

const aspectPresets = <AspectPreset>[
  AspectPreset('小红书 3:4', 3, 4, exportSize: (w: 1080, h: 1440)),
  AspectPreset('Instagram 4:5', 4, 5, exportSize: (w: 1080, h: 1350)),
  AspectPreset('方图 1:1', 1, 1, exportSize: (w: 1080, h: 1080)),
  AspectPreset('竖屏 9:16', 9, 16, exportSize: (w: 1080, h: 1920)),
];
