/// 画布比例预设（宽:高）。分“通用”和按平台分组两类。
/// 导出始终按原图像素（不损失分辨率）；[platformSize] 只作为平台推荐尺寸的参考显示。
class AspectPreset {
  const AspectPreset(this.group, this.label, this.width, this.height, {this.platformSize});

  final String group;
  final String label;
  final double width;
  final double height;
  final String? platformSize;

  bool get isOriginal => width == 0;
  double get ratio => width / height;
}

const originalPreset = AspectPreset('通用', '原比例', 0, 0);

const aspectPresets = <AspectPreset>[
  originalPreset,
  AspectPreset('通用', '1:1', 1, 1),
  AspectPreset('通用', '4:5', 4, 5),
  AspectPreset('通用', '3:4', 3, 4),
  AspectPreset('通用', '2:3', 2, 3),
  AspectPreset('通用', '9:16', 9, 16),
  AspectPreset('通用', '3:2', 3, 2),
  AspectPreset('通用', '4:3', 4, 3),
  AspectPreset('通用', '16:9', 16, 9),

  // Instagram：帖子 4:5；主页网格预览已改为 3:4（见 buffer.com/resources/instagram-grid）。
  AspectPreset('Instagram', '帖子竖图 4:5', 4, 5, platformSize: '1080×1350'),
  AspectPreset('Instagram', '方图 1:1', 1, 1, platformSize: '1080×1080'),
  AspectPreset('Instagram', '网格预览 3:4', 3, 4, platformSize: '1080×1440'),
  AspectPreset('Instagram', '快拍 / Reels 9:16', 9, 16, platformSize: '1080×1920'),
  AspectPreset('Instagram', '横图 1.91:1', 1.91, 1, platformSize: '1080×566'),

  // 微信：朋友圈无官方尺寸，以下为常用比例。
  AspectPreset('微信', '朋友圈方图 1:1', 1, 1, platformSize: '1080×1080'),
  AspectPreset('微信', '朋友圈竖图 3:4', 3, 4, platformSize: '1080×1440'),
  AspectPreset('微信', '朋友圈长竖图 9:16', 9, 16, platformSize: '1080×1920'),
  AspectPreset('微信', '公众号封面 2.35:1', 2.35, 1, platformSize: '900×383'),

  // 小红书：笔记推荐 3:4（见 youmind.com/rednote/sizes）。
  AspectPreset('小红书', '笔记竖图 3:4', 3, 4, platformSize: '1080×1440'),
  AspectPreset('小红书', '方图 1:1', 1, 1, platformSize: '1080×1080'),
  AspectPreset('小红书', '横图 4:3', 4, 3, platformSize: '1440×1080'),
  AspectPreset('小红书', '全屏图 9:16', 9, 16, platformSize: '1080×1920'), // 待用户确认
];

List<String> get aspectGroups => aspectPresets.map((p) => p.group).toSet().toList();
