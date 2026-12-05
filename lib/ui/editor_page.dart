import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/aspect_ratios.dart';
import '../core/collage_templates.dart';
import '../core/exif_caption.dart';
import '../core/layout_spec.dart';
import '../core/renderer.dart';
import '../core/shot_info.dart';
import '../core/split.dart';
import 'shot_info_panel.dart';

enum EditorMode { collage, split }

/// 编辑页：
/// - 拼图/印框：选图 → 拼图模板（按格子比例，如三张 XPan）→ 平台比例 → 印框 → 原分辨率导出
/// - 切图：一张图切成 3×3 等，按顺序导出，方便发朋友圈
class EditorPage extends StatefulWidget {
  const EditorPage({super.key});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  final _images = <String, ui.Image>{};
  final _paths = <String>[];
  EditorMode _mode = EditorMode.collage;
  AspectPreset _aspect = originalPreset;
  String _aspectGroup = '通用';
  CollageTemplate _template = collageTemplates.first;
  FrameStyle _frame = FrameStyle.polaroid;
  FitMode _fit = FitMode.crop;
  FillBackground _bg = FillBackground.solid;
  ShotInfo _info = const ShotInfo();
  bool _busy = false;

  // 切图设置
  (int, int) _splitGrid = (3, 3);
  (double, double) _splitCell = (1, 1);

  static const _gap = 0.01;

  LayoutSpec get _spec {
    final single = _template.count == 1;
    final first = _paths.isEmpty ? null : _images[_paths.first];
    // 内容比例：单张跟随照片本身；多张由模板格子比例决定。
    final double? contentAspect = single
        ? (_aspect.isOriginal && first != null ? first.width / first.height : null)
        : _template.aspectWithGap(_gap);
    final slots = _template.slots(gap: _gap);
    final base = LayoutSpec(
      aspect: 1,
      contentAspect: contentAspect,
      slots: [
        for (var i = 0; i < slots.length; i++)
          Slot(rect: slots[i].rect, imagePath: i < _paths.length ? _paths[i] : null),
      ],
      fitMode: _fit,
      background: _bg,
      frame: _frame,
      caption: _info.isEmpty ? null : _info.toCaption(),
    );
    final aspect = _aspect.isOriginal ? canvasAspectForContent(base) : _aspect.ratio;
    return LayoutSpec(
      aspect: aspect,
      contentAspect: base.contentAspect,
      slots: base.slots,
      fitMode: base.fitMode,
      background: base.background,
      frame: base.frame,
      caption: base.caption,
    );
  }

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true);
    if (res == null) return;
    for (final f in res.files) {
      final path = f.path;
      if (path == null) continue;
      final bytes = await File(path).readAsBytes();
      // 以原始像素解码，不做缩小。
      final codec = await ui.instantiateImageCodec(bytes);
      _images[path] = (await codec.getNextFrame()).image;
      _paths.add(path);
      // 第一张有 EXIF 的照片自动填参数；胶片扫描件没有 EXIF，保持手动填写的内容。
      if (_info.isEmpty) _info = await shotInfoFromExif(bytes) ?? _info;
    }
    setState(() {});
  }

  void _clear() => setState(() {
        _paths.clear();
        _images.clear();
      });

  Future<void> _savePng(ui.Image img, String path) async {
    // PNG 无损；导出像素与原图一致。
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    await File(path).writeAsBytes(png!.buffer.asUint8List());
  }

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      if (_mode == EditorMode.collage) {
        final out = await FilePicker.platform.saveFile(fileName: 'frame_studio.png');
        if (out == null) return;
        final img = await renderLayout(_spec, _images); // 原分辨率
        await _savePng(img, out);
        _toast('已导出 ${img.width}×${img.height}：$out');
      } else {
        final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: '选择切图保存的文件夹');
        if (dir == null) return;
        final src = _images[_paths.first]!;
        final tiles = await splitImage(src, _splitGrid.$1, _splitGrid.$2,
            cellW: _splitCell.$1, cellH: _splitCell.$2);
        final name = _paths.first.split(Platform.pathSeparator).last.split('.').first;
        for (var i = 0; i < tiles.length; i++) {
          // 按朋友圈顺序编号：从左到右、从上到下。
          await _savePng(tiles[i], '$dir${Platform.pathSeparator}${name}_${(i + 1).toString().padLeft(2, '0')}.png');
        }
        _toast('已导出 ${tiles.length} 张，每张 ${tiles.first.width}×${tiles.first.height}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  @override
  Widget build(BuildContext context) {
    final spec = _spec;
    final splitSrc = _paths.isEmpty ? null : _images[_paths.first];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Frame Studio'),
        actions: [
          SegmentedButton<EditorMode>(
            segments: const [
              ButtonSegment(value: EditorMode.collage, label: Text('印框 / 拼图')),
              ButtonSegment(value: EditorMode.split, label: Text('切图')),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(width: 8),
          IconButton(onPressed: _pick, icon: const Icon(Icons.add_photo_alternate), tooltip: '导入照片'),
          IconButton(onPressed: _paths.isEmpty ? null : _clear, icon: const Icon(Icons.delete_outline), tooltip: '清空'),
          IconButton(
            onPressed: _paths.isEmpty || _busy ? null : _export,
            icon: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save_alt),
            tooltip: '导出（原分辨率）',
          ),
        ],
      ),
      body: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: _mode == EditorMode.collage
                    ? AspectRatio(aspectRatio: spec.aspect, child: CustomPaint(painter: _Preview(spec, _images)))
                    : splitSrc == null
                        ? const Text('导入一张照片来切图')
                        : AspectRatio(
                            aspectRatio: splitSrc.width / splitSrc.height,
                            child: CustomPaint(painter: _SplitPreview(splitSrc, _splitGrid, _splitCell)),
                          ),
              ),
            ),
          ),
          SizedBox(width: 300, child: _mode == EditorMode.collage ? _collageControls() : _splitControls()),
        ],
      ),
    );
  }

  Widget _chips<T>(String title, List<(T, String)> items, T selected, ValueChanged<T> onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (v, label) in items)
            ChoiceChip(label: Text(label), selected: v == selected, onSelected: (_) => setState(() => onTap(v))),
        ]),
      ]),
    );
  }

  Widget _collageControls() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _chips('拼图模板（按格子比例）', [for (final t in collageTemplates) (t, t.label)], _template, (v) => _template = v),
        _chips('比例', [for (final g in aspectGroups) (g, g)], _aspectGroup, (v) => _aspectGroup = v),
        _chips(
          _aspect.platformSize == null ? '' : '平台推荐 ${_aspect.platformSize}（导出仍保持原图像素）',
          [for (final a in aspectPresets.where((a) => a.group == _aspectGroup)) (a, a.label)],
          _aspect,
          (v) => _aspect = v,
        ),
        _chips('印框', const [
          (FrameStyle.none, '无'),
          (FrameStyle.even, '白边'),
          (FrameStyle.polaroid, '拍立得'),
          (FrameStyle.exifBar, '参数水印'),
        ], _frame, (v) => _frame = v),
        _chips('照片放进格子的方式', const [
          ((FitMode.crop, FillBackground.solid), '裁切铺满'),
          ((FitMode.fill, FillBackground.solid), '完整+纯色'),
          ((FitMode.fill, FillBackground.blur), '完整+模糊'),
        ], (_fit, _fit == FitMode.crop ? FillBackground.solid : _bg), (v) {
          _fit = v.$1;
          _bg = v.$2;
        }),
        Text('已导入 ${_paths.length} 张，模板需要 ${_template.count} 张',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        ShotInfoPanel(info: _info, onChanged: (v) => setState(() => _info = v)),
      ],
    );
  }

  Widget _splitControls() {
    final src = _paths.isEmpty ? null : _images[_paths.first];
    String tileInfo = '';
    if (src != null) {
      final crop = cropRectFor(Size(src.width.toDouble(), src.height.toDouble()),
          _splitGrid.$1 * _splitCell.$1 / (_splitGrid.$2 * _splitCell.$2));
      tileInfo = '每张 ${(crop.width / _splitGrid.$1).round()}×${(crop.height / _splitGrid.$2).round()} 像素（原图像素，不缩放）';
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _chips('切成', const [((3, 3), '3×3 九宫格'), ((3, 1), '1 行 3 张'), ((3, 2), '2 行 3 张'), ((2, 2), '2×2')],
            _splitGrid, (v) => _splitGrid = v),
        _chips('每张比例', const [((1.0, 1.0), '1:1'), ((3.0, 4.0), '3:4'), ((4.0, 5.0), '4:5')], _splitCell,
            (v) => _splitCell = v),
        Text('使用导入的第一张照片。按从左到右、从上到下编号导出。', style: Theme.of(context).textTheme.bodySmall),
        if (tileInfo.isNotEmpty) Text(tileInfo, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _Preview extends CustomPainter {
  _Preview(this.spec, this.images);
  final LayoutSpec spec;
  final Map<String, ui.Image> images;

  @override
  void paint(Canvas canvas, Size size) => paintLayout(canvas, size, spec, images);

  @override
  bool shouldRepaint(covariant _Preview old) => true;
}

/// 切图预览：整图 + 裁切范围 + 网格线。
class _SplitPreview extends CustomPainter {
  _SplitPreview(this.img, this.grid, this.cell);
  final ui.Image img;
  final (int, int) grid;
  final (double, double) cell;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Size(img.width.toDouble(), img.height.toDouble());
    canvas.drawImageRect(img, Offset.zero & src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
    final k = size.width / src.width;
    final c = cropRectFor(src, grid.$1 * cell.$1 / (grid.$2 * cell.$2));
    final r = Rect.fromLTWH(c.left * k, c.top * k, c.width * k, c.height * k);
    // 裁掉的部分压暗。
    final dim = Paint()..color = const Color(0x99000000);
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRect(r)),
      dim,
    );
    final line = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..strokeWidth = 1.5;
    for (var i = 1; i < grid.$1; i++) {
      final x = r.left + r.width * i / grid.$1;
      canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), line);
    }
    for (var j = 1; j < grid.$2; j++) {
      final y = r.top + r.height * j / grid.$2;
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), line);
    }
    canvas.drawRect(r, line..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(covariant _SplitPreview old) => true;
}
