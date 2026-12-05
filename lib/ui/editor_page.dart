import 'dart:io';
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/aspect_ratios.dart';
import '../core/collage_templates.dart';
import '../core/exif_caption.dart';
import '../core/layout_spec.dart';
import '../core/photo_item.dart';
import '../core/renderer.dart';
import '../core/settings.dart';
import '../core/shot_info.dart';
import '../core/split.dart';
import 'photo_tray.dart';
import 'shot_info_panel.dart';

enum EditorMode { collage, split }

/// 预览区背景，避免白色印框和界面混在一起。
enum PreviewBg { dark, black, checker, light }

const _imageExts = {'jpg', 'jpeg', 'png', 'heic', 'heif', 'webp', 'tif', 'tiff', 'bmp'};

class EditorPage extends StatefulWidget {
  const EditorPage({super.key});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  final _photos = <PhotoItem>[];
  PhotoItem? _current;
  EditorMode _mode = EditorMode.collage;
  AspectPreset _aspect = originalPreset;
  String _aspectGroup = '通用';
  CollageTemplate _template = collageTemplates.first;
  FrameStyle _frame = FrameStyle.exifBar;
  Color _frameColor = const Color(0xFFFFFFFF);
  FitMode _fit = FitMode.crop;
  FillBackground _bg = FillBackground.solid;
  Set<String> _fields = {...ShotInfo.allFields};
  PreviewBg _previewBg = PreviewBg.dark;
  String? _outDir;
  bool _busy = false;
  bool _dragging = false;

  // 切图
  (int, int) _splitGrid = (3, 3);
  (double, double) _splitCell = (1, 1);
  Offset _splitFocus = Offset.zero;
  double _splitZoom = 1;

  double _gap = 0.01; // 拼图间距（占内容短边比例）
  double _frameWidth = 0.04; // 边框宽度（占画布短边比例）
  int _memCounter = 0;

  List<PhotoItem> get _selected => _photos.where((p) => p.selected).toList();

  @override
  void initState() {
    super.initState();
    AppSettings.outputDir().then((d) => setState(() => _outDir = d));
    AppSettings.fields().then((f) => setState(() => _fields = f));
  }

  // ---------- 版面 ----------

  /// [photos] 为放进拼图的照片；单张模板时传当前照片。
  LayoutSpec _specFor(List<PhotoItem> photos) {
    final single = _template.count == 1;
    final first = photos.isEmpty ? null : photos.first;
    final double? contentAspect = single
        ? (_aspect.isOriginal && first != null ? first.image.width / first.image.height : null)
        : _template.aspectWithGap(_gap);
    final slots = _template.slots(gap: _gap);
    // 拼图时参数取第一张；该照片关闭“印参数”则不印。
    final info = first != null && first.printInfo && !first.info.isEmpty ? first.info : null;
    final base = LayoutSpec(
      aspect: 1,
      contentAspect: contentAspect,
      slots: [
        for (var i = 0; i < slots.length; i++)
          Slot(rect: slots[i].rect, imagePath: i < photos.length ? photos[i].path : null),
      ],
      fitMode: _fit,
      background: _bg,
      backgroundColor: _frameColor,
      frame: _frame,
      frameWidth: _frameWidth,
      gap: _gap,
      info: info,
      fields: _fields,
    );
    return base.copyWith(aspect: _aspect.isOriginal ? canvasAspectForContent(base) : _aspect.ratio);
  }

  List<PhotoItem> get _previewPhotos {
    if (_template.count == 1) return _current == null ? [] : [_current!];
    return _selected.take(_template.count).toList();
  }

  Map<String, ui.Image> get _imageMap => {for (final p in _photos) p.path: p.image};

  // ---------- 导入 / 候选区 ----------

  Future<void> _addFiles(Iterable<String> paths) async {
    for (final path in paths) {
      final ext = path.split('.').last.toLowerCase();
      if (!_imageExts.contains(ext) || _photos.any((p) => p.path == path)) continue;
      try {
        final bytes = await File(path).readAsBytes();
        // 原图按原始像素解码，不做缩小。
        final image = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
        final thumb = (await (await ui.instantiateImageCodec(bytes, targetWidth: 240)).getNextFrame()).image;
        final exif = await shotInfoFromExif(bytes);
        final item = PhotoItem(path: path, image: image, thumb: thumb, info: exif ?? const ShotInfo(), hasExif: exif != null);
        // 没有 EXIF 的（胶片扫描件）默认沿用上一张手动填写的机身/镜头/胶卷。
        if (exif == null && _current != null && !_current!.hasExif) {
          final c = _current!.info;
          item.info = ShotInfo(camera: c.camera, lens: c.lens, film: c.film, iso: c.iso);
        }
        _photos.add(item);
        _current ??= item;
      } catch (e) {
        _toast('无法打开 $path');
      }
    }
    setState(() {});
  }

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true);
    if (res != null) await _addFiles(res.files.map((f) => f.path).whereType<String>());
  }

  void _remove(PhotoItem p) => setState(() {
        _photos.remove(p);
        if (identical(_current, p)) _current = _photos.isEmpty ? null : _photos.first;
      });

  // ---------- 导出 ----------

  Future<String?> _ensureOutDir({bool force = false}) async {
    if (_outDir != null && !force && Directory(_outDir!).existsSync()) return _outDir;
    final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: '选择输出文件夹');
    if (dir == null) return null;
    await AppSettings.setOutputDir(dir);
    setState(() => _outDir = dir);
    return dir;
  }

  String _uniquePath(String dir, String base) {
    final sep = Platform.pathSeparator;
    var path = '$dir$sep$base.png';
    var n = 2;
    while (File(path).existsSync()) {
      path = '$dir$sep${base}_$n.png';
      n++;
    }
    return path;
  }

  Future<void> _savePng(ui.Image img, String path) async {
    // PNG 无损；导出像素按原图计算。
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    await File(path).writeAsBytes(png!.buffer.asUint8List());
  }

  Future<void> _export() async {
    final dir = await _ensureOutDir();
    if (dir == null) return;
    setState(() => _busy = true);
    try {
      if (_mode == EditorMode.split) {
        final p = _current!;
        final tiles = await splitImage(p.image, _splitGrid.$1, _splitGrid.$2,
            cellW: _splitCell.$1, cellH: _splitCell.$2, focus: _splitFocus, zoom: _splitZoom);
        for (var i = 0; i < tiles.length; i++) {
          // 按朋友圈顺序编号：从左到右、从上到下。
          await _savePng(tiles[i], _uniquePath(dir, '${p.baseName}_${(i + 1).toString().padLeft(2, '0')}'));
        }
        _toast('已导出 ${tiles.length} 张（每张 ${tiles.first.width}×${tiles.first.height}）到 $dir');
      } else if (_template.count == 1) {
        // 单张模板：每张选用的照片各自加框导出（批量）。
        final list = _selected;
        for (final p in list) {
          final img = await renderLayout(_specFor([p]), _imageMap);
          await _savePng(img, _uniquePath(dir, '${p.baseName}_frame'));
        }
        _toast('已导出 ${list.length} 张到 $dir');
      } else {
        final img = await renderLayout(_specFor(_previewPhotos), _imageMap);
        await _savePng(img, _uniquePath(dir, 'collage_${DateTime.now().millisecondsSinceEpoch}'));
        _toast('已导出拼图 ${img.width}×${img.height} 到 $dir');
      }
    } catch (e) {
      _toast('导出失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 裁切/切图结果直接放进候选区，可再用来拼图或加框，不用导出再导入。
  Future<void> _splitToTray() async {
    final src = _current!;
    setState(() => _busy = true);
    try {
      final tiles = await splitImage(src.image, _splitGrid.$1, _splitGrid.$2,
          cellW: _splitCell.$1, cellH: _splitCell.$2, focus: _splitFocus, zoom: _splitZoom);
      final insertAt = _photos.indexOf(src) + 1;
      final added = <PhotoItem>[];
      for (var i = 0; i < tiles.length; i++) {
        _memCounter++;
        final suffix = tiles.length == 1 ? 'crop' : (i + 1).toString().padLeft(2, '0');
        final item = PhotoItem(
          // 内存中的图片，路径只作标识；导出时用 baseName 命名。
          path: 'memory/${src.baseName}_${suffix}_$_memCounter.png',
          image: tiles[i],
          thumb: await _thumbOf(tiles[i]),
          info: src.info,
          hasExif: src.hasExif,
        )..printInfo = src.printInfo;
        added.add(item);
      }
      _photos.insertAll(insertAt, added);
      // 原图取消勾选，避免和切出来的图一起被拼进去。
      src.selected = false;
      _current = added.first;
      _toast('已加入候选区 ${added.length} 张，原图已取消勾选');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<ui.Image> _thumbOf(ui.Image img) async {
    const w = 240.0;
    final h = w * img.height / img.width;
    final rec = ui.PictureRecorder();
    Canvas(rec).drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(0, 0, w, h), Paint()..filterQuality = FilterQuality.medium);
    return rec.endRecording().toImage(w.toInt(), h.round().clamp(1, 100000));
  }

  void _toast(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  // ---------- 界面 ----------

  @override
  Widget build(BuildContext context) {
    final canExport = !_busy &&
        (_mode == EditorMode.split ? _current != null : (_template.count == 1 ? _selected.isNotEmpty : _previewPhotos.isNotEmpty));
    final outParts = _outDir?.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).toList() ?? const <String>[];
    final String? outName = outParts.isEmpty ? null : outParts.last;

    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (d) {
        setState(() => _dragging = false);
        _addFiles(d.files.map((f) => f.path));
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Frame Studio'),
          actions: [
            SegmentedButton<EditorMode>(
              segments: const [
                ButtonSegment(value: EditorMode.collage, label: Text('印框 / 拼图'), icon: Icon(Icons.crop_original)),
                ButtonSegment(value: EditorMode.split, label: Text('切图'), icon: Icon(Icons.grid_on)),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            const SizedBox(width: 12),
            Tooltip(
              message: _outDir == null ? '还没有设置输出文件夹' : '输出到：$_outDir（点击更改）',
              child: OutlinedButton.icon(
                onPressed: () => _ensureOutDir(force: true),
                icon: const Icon(Icons.folder_outlined),
                label: Text(outName == null ? '设置输出文件夹' : '输出：$outName'),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: canExport ? _export : null,
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_alt),
              label: const Text('导出（原分辨率）'),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: Row(children: [
              Expanded(child: _previewArea()),
              Container(
                width: 340,
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
                ),
                child: _mode == EditorMode.collage ? _collageControls() : _splitControls(),
              ),
            ]),
          ),
          PhotoTray(
            photos: _photos,
            current: _current,
            dragging: _dragging,
            onTap: (p) => setState(() => _current = p),
            onToggle: (p) => setState(() => p.selected = !p.selected),
            onRemove: _remove,
            onReorder: (o, n) => setState(() {
              if (n > o) n--;
              _photos.insert(n, _photos.removeAt(o));
            }),
            onAdd: _pick,
          ),
        ]),
      ),
    );
  }

  Widget _previewArea() {
    final bgColor = switch (_previewBg) {
      PreviewBg.dark => const Color(0xFF2B2B2E),
      PreviewBg.black => Colors.black,
      PreviewBg.checker => const Color(0xFF3A3A3A),
      PreviewBg.light => const Color(0xFFE6E6E6),
    };
    Widget content;
    if (_mode == EditorMode.collage) {
      final spec = _specFor(_previewPhotos);
      content = _photos.isEmpty
          ? const Text('把照片拖进窗口，或点下方候选区导入', style: TextStyle(color: Colors.white54))
          : AspectRatio(
              aspectRatio: spec.aspect,
              child: DecoratedBox(
                decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 16)]),
                child: CustomPaint(painter: _Preview(spec, _imageMap)),
              ),
            );
    } else {
      content = _current == null ? const Text('在候选区选一张照片来切图', style: TextStyle(color: Colors.white54)) : _splitPreview(_current!.image);
    }
    return Stack(children: [
      Positioned.fill(
        child: CustomPaint(
          painter: _previewBg == PreviewBg.checker ? _CheckerPainter() : null,
          child: ColoredBox(color: _previewBg == PreviewBg.checker ? Colors.transparent : bgColor),
        ),
      ),
      Positioned.fill(child: Padding(padding: const EdgeInsets.all(32), child: Center(child: content))),
      Positioned(
        right: 12,
        top: 12,
        child: SegmentedButton<PreviewBg>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: PreviewBg.dark, tooltip: '深灰背景', icon: Icon(Icons.brightness_3, size: 16)),
            ButtonSegment(value: PreviewBg.black, tooltip: '黑色背景', icon: Icon(Icons.circle, size: 16)),
            ButtonSegment(value: PreviewBg.checker, tooltip: '棋盘格背景', icon: Icon(Icons.grid_4x4, size: 16)),
            ButtonSegment(value: PreviewBg.light, tooltip: '浅色背景', icon: Icon(Icons.circle_outlined, size: 16)),
          ],
          selected: {_previewBg},
          onSelectionChanged: (s) => setState(() => _previewBg = s.first),
        ),
      ),
    ]);
  }

  Widget _splitPreview(ui.Image img) {
    final aspect = _splitGrid.$1 * _splitCell.$1 / (_splitGrid.$2 * _splitCell.$2);
    return AspectRatio(
      aspectRatio: img.width / img.height,
      child: LayoutBuilder(builder: (context, box) {
        final view = box.biggest;
        final crop = cropRectFor(view, aspect, _splitFocus, _splitZoom);
        return MouseRegion(
          cursor: SystemMouseCursors.move,
          child: GestureDetector(
            // 拖动移动裁切框
            onPanUpdate: (d) {
              final freeX = (view.width - crop.width) / 2, freeY = (view.height - crop.height) / 2;
              setState(() {
                _splitFocus = Offset(
                  freeX > 0 ? (_splitFocus.dx + d.delta.dx / freeX).clamp(-1.0, 1.0) : 0,
                  freeY > 0 ? (_splitFocus.dy + d.delta.dy / freeY).clamp(-1.0, 1.0) : 0,
                );
              });
            },
            child: Listener(
              // 滚轮缩放裁切框
              onPointerSignal: (e) {
                if (e is PointerScrollEvent) {
                  setState(() => _splitZoom = (_splitZoom - e.scrollDelta.dy / 1000).clamp(0.2, 1.0));
                }
              },
              child: CustomPaint(painter: _SplitPreview(img, _splitGrid, crop)),
            ),
          ),
        );
      }),
    );
  }

  Widget _chips<T>(String title, List<(T, String)> items, T selected, ValueChanged<T> onTap, {String? help}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title.isNotEmpty)
          Row(children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            if (help != null)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Tooltip(message: help, child: const Icon(Icons.help_outline, size: 16)),
              ),
          ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (v, label) in items)
            ChoiceChip(label: Text(label), selected: v == selected, onSelected: (_) => setState(() => onTap(v))),
        ]),
      ]),
    );
  }

  Widget _collageControls() {
    final cur = _current;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          Text('推荐组合', style: Theme.of(context).textTheme.titleSmall),
          const Padding(
            padding: EdgeInsets.only(left: 4),
            child: Tooltip(
              message: '一键设置拼图模板 + 平台比例 + 白边。\nXPan 65:24 每条高约为宽的 0.37：9:16 放 4 条刚好宽度占满，3:4 放 3 或 4 条。',
              child: Icon(Icons.help_outline, size: 16),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final r in collageRecipes)
            Tooltip(
              message: r.note ?? '',
              child: ActionChip(
                label: Text(r.label),
                onPressed: () => setState(() {
                  _template = r.template;
                  _aspectGroup = r.aspectGroup;
                  _aspect = aspectPresets.firstWhere((a) => a.group == r.aspectGroup && a.label == r.aspectLabel);
                  if (_frame == FrameStyle.none) _frame = FrameStyle.even;
                  _fit = FitMode.crop;
                }),
              ),
            ),
        ]),
        const Divider(height: 24),
        _chips('印框样式', const [
          (FrameStyle.exifBar, '参数栏'),
          (FrameStyle.polaroid, '拍立得'),
          (FrameStyle.blurCard, '模糊卡片'),
          (FrameStyle.even, '等宽边'),
          (FrameStyle.none, '无框'),
        ], _frame, (v) => _frame = v,
            help: '参数栏：底部一条信息栏，左边机身镜头、右边参数日期。\n拍立得：底边加厚，参数居中。\n模糊卡片：原图模糊做背景，照片带圆角阴影。'),
        if (_frame != FrameStyle.blurCard && _frame != FrameStyle.none)
          _chips('边框颜色', const [
            (Color(0xFFFFFFFF), '白'),
            (Color(0xFFF3EFE6), '米白'),
            (Color(0xFF1C1C1C), '黑'),
          ], _frameColor, (v) => _frameColor = v),
        _chips('拼图模板', [for (final t in collageTemplates) (t, t.label)], _template, (v) => _template = v,
            help: '“单张”时预览当前照片，导出会把所有勾选的照片各自加框（批量）。\n多张模板按候选区顺序取勾选的照片，可拖动缩略图调整顺序。'),
        _chips('比例', [for (final g in aspectGroups) (g, g)], _aspectGroup, (v) => _aspectGroup = v),
        _chips(
          _aspect.platformSize == null ? '' : '平台推荐 ${_aspect.platformSize}（导出仍保持原图像素）',
          [for (final a in aspectPresets.where((a) => a.group == _aspectGroup)) (a, a.label)],
          _aspect,
          (v) => _aspect = v,
        ),
        _chips('照片放进格子的方式', const [
          ((FitMode.crop, FillBackground.solid), '裁切铺满'),
          ((FitMode.fill, FillBackground.solid), '完整 + 纯色'),
          ((FitMode.fill, FillBackground.blur), '完整 + 模糊'),
        ], (_fit, _fit == FitMode.crop ? FillBackground.solid : _bg), (v) {
          _fit = v.$1;
          _bg = v.$2;
        }),
        Text('边框宽度', style: Theme.of(context).textTheme.titleSmall),
        Slider(value: _frameWidth, min: 0, max: 0.12, onChanged: (v) => setState(() => _frameWidth = v)),
        if (_template.count > 1) ...[
          Text('拼图间距', style: Theme.of(context).textTheme.titleSmall),
          Slider(value: _gap, min: 0, max: 0.08, onChanged: (v) => setState(() => _gap = v)),
        ],
        Text('已勾选 ${_selected.length} 张${_template.count > 1 ? '，模板需要 ${_template.count} 张' : ''}',
            style: Theme.of(context).textTheme.bodySmall),
        const Divider(height: 24),
        if (cur == null)
          const Text('导入照片后可在这里编辑拍摄参数和预设。')
        else
          ShotInfoPanel(
            photoKey: cur.path,
            info: cur.info,
            hasExif: cur.hasExif,
            onChanged: (v) => setState(() => cur.info = v),
            printInfo: cur.printInfo,
            onPrintChanged: (v) => setState(() => cur.printInfo = v),
            fields: _fields,
            onFieldsChanged: (f) {
              setState(() => _fields = f);
              AppSettings.setFields(f);
            },
            onApplyToAll: () => setState(() {
              for (final p in _selected) {
                if (!identical(p, cur)) p.info = cur.info;
              }
              _toast('已把当前参数应用到 ${_selected.length} 张照片');
            }),
          ),
      ],
    );
  }

  Widget _splitControls() {
    final img = _current?.image;
    String tileInfo = '';
    if (img != null) {
      final crop = cropRectFor(Size(img.width.toDouble(), img.height.toDouble()),
          _splitGrid.$1 * _splitCell.$1 / (_splitGrid.$2 * _splitCell.$2), _splitFocus, _splitZoom);
      tileInfo = '每张 ${(crop.width / _splitGrid.$1).round()}×${(crop.height / _splitGrid.$2).round()} 像素（直接取原图像素）';
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _chips('切成', const [((1, 1), '只裁切 1 张'), ((3, 3), '3×3 九宫格'), ((3, 1), '1 行 3 张'), ((3, 2), '2 行 3 张'), ((2, 2), '2×2')],
            _splitGrid, (v) => _splitGrid = v),
        _chips('每张比例', const [
          ((1.0, 1.0), '1:1'),
          ((3.0, 4.0), '3:4'),
          ((4.0, 5.0), '4:5'),
          ((3.0, 2.0), '3:2'),
          ((16.0, 9.0), '16:9'),
          ((9.0, 16.0), '9:16'),
          ((65.0, 24.0), 'XPan 65:24'),
        ], _splitCell,
            (v) => _splitCell = v),
        Text('切割区域', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        const Text('在预览图上拖动选择位置，滚轮或下面的滑块调整大小。', style: TextStyle(fontSize: 12)),
        Slider(
          value: _splitZoom,
          min: 0.2,
          max: 1,
          label: '${(_splitZoom * 100).round()}%',
          divisions: 80,
          onChanged: (v) => setState(() => _splitZoom = v),
        ),
        TextButton.icon(
          onPressed: () => setState(() {
            _splitFocus = Offset.zero;
            _splitZoom = 1;
          }),
          icon: const Icon(Icons.center_focus_strong_outlined),
          label: const Text('重置为居中最大'),
        ),
        const SizedBox(height: 8),
        if (tileInfo.isNotEmpty) Text(tileInfo, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Text('使用候选区里当前选中的照片，按从左到右、从上到下编号导出。', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 16),
        FilledButton.tonalIcon(
          onPressed: img == null || _busy ? null : _splitToTray,
          icon: const Icon(Icons.input),
          label: const Text('加入候选区（不导出，可直接拿去拼图）'),
        ),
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

/// 切图预览：整图 + 裁切框 + 网格线。[crop] 为预览坐标。
class _SplitPreview extends CustomPainter {
  _SplitPreview(this.img, this.grid, this.crop);
  final ui.Image img;
  final (int, int) grid;
  final Rect crop;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Size(img.width.toDouble(), img.height.toDouble());
    canvas.drawImageRect(img, Offset.zero & src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
    final r = crop;
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRect(r)),
      Paint()..color = const Color(0xAA000000),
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

class _CheckerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const s = 16.0;
    final a = Paint()..color = const Color(0xFF3A3A3A);
    final b = Paint()..color = const Color(0xFF4A4A4A);
    for (var y = 0.0; y < size.height; y += s) {
      for (var x = 0.0; x < size.width; x += s) {
        canvas.drawRect(Rect.fromLTWH(x, y, s, s), ((x + y) / s).round().isEven ? a : b);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
