import 'package:flutter/material.dart';

import '../core/shot_info.dart';

/// 拍摄参数编辑：数码照片自动读 EXIF 后可修改；胶片照片手动填写，或套用/保存预设。
class ShotInfoPanel extends StatefulWidget {
  const ShotInfoPanel({super.key, required this.info, required this.onChanged});

  final ShotInfo info;
  final ValueChanged<ShotInfo> onChanged;

  @override
  State<ShotInfoPanel> createState() => _ShotInfoPanelState();
}

class _ShotInfoPanelState extends State<ShotInfoPanel> {
  final _store = ShotPresetStore();
  Map<String, ShotInfo> _presets = ShotPresetStore.builtIn;
  late final Map<String, TextEditingController> _c;

  static const _fields = <(String, String)>[
    ('camera', '机身'),
    ('lens', '镜头'),
    ('film', '胶卷（胶片照片填写）'),
    ('focalLength', '焦距 mm'),
    ('aperture', '光圈 f/'),
    ('shutter', '快门 如 1/125'),
    ('iso', 'ISO'),
    ('date', '日期'),
  ];

  @override
  void initState() {
    super.initState();
    _c = {for (final (k, _) in _fields) k: TextEditingController()};
    _sync(widget.info);
    _store.load().then((p) => mounted ? setState(() => _presets = p) : null);
  }

  @override
  void didUpdateWidget(ShotInfoPanel old) {
    super.didUpdateWidget(old);
    if (old.info != widget.info) _sync(widget.info);
  }

  void _sync(ShotInfo info) {
    final j = info.toJson();
    for (final e in _c.entries) {
      if (e.value.text != j[e.key]) e.value.text = j[e.key] ?? '';
    }
  }

  ShotInfo _read() => ShotInfo.fromJson({for (final e in _c.entries) e.key: e.value.text});

  /// 套用预设：只覆盖预设里非空的字段，保留用户已填的光圈快门等。
  void _apply(ShotInfo p) {
    final cur = _read().toJson();
    p.toJson().forEach((k, v) {
      if (v.isNotEmpty) cur[k] = v;
    });
    widget.onChanged(ShotInfo.fromJson(cur));
  }

  Future<void> _savePreset() async {
    final name = TextEditingController(text: _read().film.isNotEmpty ? _read().film : _read().camera);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('保存为预设'),
        content: TextField(controller: name, decoration: const InputDecoration(labelText: '预设名称')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    // 预设只存机身、镜头、胶卷、ISO；每张不同的光圈快门日期不存。
    final i = _read();
    await _store.save(name.text.trim(), ShotInfo(camera: i.camera, lens: i.lens, film: i.film, iso: i.iso));
    final p = await _store.load();
    if (mounted) setState(() => _presets = p);
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Expanded(child: Text('拍摄参数（印在拍立得/参数水印框上）')),
          PopupMenuButton<String>(
            tooltip: '套用预设',
            icon: const Icon(Icons.camera_roll_outlined),
            itemBuilder: (_) => [for (final k in _presets.keys) PopupMenuItem(value: k, child: Text(k))],
            onSelected: (k) => _apply(_presets[k]!),
          ),
          IconButton(tooltip: '保存为预设', icon: const Icon(Icons.bookmark_add_outlined), onPressed: _savePreset),
        ]),
        for (final (k, label) in _fields)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextField(
              controller: _c[k],
              decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
              onChanged: (_) => widget.onChanged(_read()),
            ),
          ),
      ],
    );
  }
}
