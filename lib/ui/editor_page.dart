import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/aspect_ratios.dart';
import '../core/exif_caption.dart';
import '../core/layout_spec.dart';
import '../core/renderer.dart';
import '../core/shot_info.dart';
import 'shot_info_panel.dart';

/// MVP 编辑页：选图 → 选印框/比例/拼图 → 预览 → 导出。
class EditorPage extends StatefulWidget {
  const EditorPage({super.key});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  final _images = <String, ui.Image>{};
  final _paths = <String>[];
  AspectPreset _aspect = aspectPresets.first;
  FrameStyle _frame = FrameStyle.polaroid;
  FitMode _fit = FitMode.fill;
  FillBackground _bg = FillBackground.solid;
  (int, int) _grid = (1, 1);
  ShotInfo _info = const ShotInfo();

  LayoutSpec get _spec {
    final slots = LayoutSpec.grid(_grid.$1, _grid.$2);
    return LayoutSpec(
      aspectWidth: _aspect.width,
      aspectHeight: _aspect.height,
      slots: [
        for (var i = 0; i < slots.length; i++)
          Slot(rect: slots[i].rect, imagePath: i < _paths.length ? _paths[i] : null),
      ],
      fitMode: _fit,
      background: _bg,
      frame: _frame,
      caption: _info.isEmpty ? null : _info.toCaption(),
    );
  }

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true);
    if (res == null) return;
    for (final f in res.files) {
      final path = f.path;
      if (path == null) continue;
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      _images[path] = (await codec.getNextFrame()).image;
      _paths.add(path);
      // 第一张有 EXIF 的照片自动填参数；胶片扫描件没有 EXIF，保持手动填写的内容。
      if (_info.isEmpty) _info = await shotInfoFromExif(bytes) ?? _info;
    }
    setState(() {});
  }

  Future<void> _export() async {
    final out = await FilePicker.platform.saveFile(fileName: 'frame_studio.png');
    if (out == null) return;
    final width = _aspect.exportSize?.w ?? 2160;
    final img = await renderLayout(_spec, _images, width);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    await File(out).writeAsBytes(png!.buffer.asUint8List());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已导出：$out')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Frame Studio'),
        actions: [
          IconButton(onPressed: _pick, icon: const Icon(Icons.add_photo_alternate), tooltip: '导入照片'),
          IconButton(onPressed: _paths.isEmpty ? null : _export, icon: const Icon(Icons.save_alt), tooltip: '导出'),
        ],
      ),
      body: Row(
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: _aspect.ratio,
                child: CustomPaint(painter: _Preview(_spec, _images)),
              ),
            ),
          ),
          SizedBox(width: 260, child: _controls()),
        ],
      ),
    );
  }

  Widget _controls() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('比例'),
        Wrap(spacing: 6, children: [
          for (final a in aspectPresets)
            ChoiceChip(label: Text(a.label), selected: a == _aspect, onSelected: (_) => setState(() => _aspect = a)),
        ]),
        const SizedBox(height: 12),
        const Text('印框'),
        Wrap(spacing: 6, children: [
          for (final (f, label) in [
            (FrameStyle.none, '无'),
            (FrameStyle.even, '白边'),
            (FrameStyle.polaroid, '拍立得'),
            (FrameStyle.exifBar, '参数水印'),
          ])
            ChoiceChip(label: Text(label), selected: f == _frame, onSelected: (_) => setState(() => _frame = f)),
        ]),
        const SizedBox(height: 12),
        const Text('裁切 / 填充'),
        Wrap(spacing: 6, children: [
          ChoiceChip(label: const Text('裁切'), selected: _fit == FitMode.crop, onSelected: (_) => setState(() => _fit = FitMode.crop)),
          ChoiceChip(label: const Text('纯色填充'), selected: _fit == FitMode.fill && _bg == FillBackground.solid,
              onSelected: (_) => setState(() { _fit = FitMode.fill; _bg = FillBackground.solid; })),
          ChoiceChip(label: const Text('模糊填充'), selected: _fit == FitMode.fill && _bg == FillBackground.blur,
              onSelected: (_) => setState(() { _fit = FitMode.fill; _bg = FillBackground.blur; })),
        ]),
        const SizedBox(height: 12),
        const Text('拼图'),
        Wrap(spacing: 6, children: [
          for (final g in [(1, 1), (2, 1), (2, 2), (3, 3)])
            ChoiceChip(label: Text('${g.$1}×${g.$2}'), selected: g == _grid, onSelected: (_) => setState(() => _grid = g)),
        ]),
        const SizedBox(height: 12),
        ShotInfoPanel(info: _info, onChanged: (v) => setState(() => _info = v)),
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
