import 'package:flutter/material.dart';

import '../core/shot_info.dart';
import 'caption_lines_editor.dart';

/// 拍摄参数面板（作用于当前选中的照片）：
/// - 开关：这张照片是否印参数
/// - 字段开关：印哪些字段（全局）
/// - 预设：内置胶卷 + 我的预设，一键套用；可保存、删除
/// - 手动编辑各字段（胶片照片没有 EXIF 时在这里填写）
class ShotInfoPanel extends StatefulWidget {
  const ShotInfoPanel({
    super.key,
    required this.photoKey,
    required this.info,
    required this.onChanged,
    required this.printInfo,
    required this.onPrintChanged,
    required this.lines,
    required this.onLinesChanged,
    this.styleControls,
    required this.onApplyToAll,
    this.hasExif = false,
  });

  /// 当前照片的标识，切换照片时刷新输入框。
  final String photoKey;
  final ShotInfo info;
  final ValueChanged<ShotInfo> onChanged;
  final bool printInfo;
  final ValueChanged<bool> onPrintChanged;
  final List<List<String>> lines;
  final ValueChanged<List<List<String>>> onLinesChanged;

  /// 文字样式（字体、大小、颜色、位置…）：只在印参数时显示。
  final Widget? styleControls;
  final VoidCallback onApplyToAll;
  final bool hasExif;

  @override
  State<ShotInfoPanel> createState() => _ShotInfoPanelState();
}

class _ShotInfoPanelState extends State<ShotInfoPanel> {
  final _store = ShotPresetStore();
  Map<String, ShotInfo> _mine = {};
  late final Map<String, TextEditingController> _c;

  static const _hints = <String, String>{
    'camera': '机身，如 Leica M6',
    'lens': '镜头，如 Summicron 35mm f/2',
    'film': '胶卷，如 Kodak Portra 400',
    'focalLength': '焦距 mm，如 35',
    'aperture': '光圈，如 8',
    'shutter': '快门，如 1/125',
    'iso': 'ISO，如 400',
    'date': '日期，如 2026.12.05',
  };

  @override
  void initState() {
    super.initState();
    _c = {for (final k in _hints.keys) k: TextEditingController()};
    _sync(widget.info);
    _reload();
  }

  Future<void> _reload() async {
    final m = await _store.loadUser();
    if (mounted) setState(() => _mine = m);
  }

  @override
  void didUpdateWidget(ShotInfoPanel old) {
    super.didUpdateWidget(old);
    if (old.photoKey != widget.photoKey || old.info != widget.info) _sync(widget.info);
  }

  void _sync(ShotInfo info) {
    final j = info.toJson();
    for (final e in _c.entries) {
      if (e.value.text != j[e.key]) e.value.text = j[e.key] ?? '';
    }
  }

  ShotInfo _read() => ShotInfo.fromJson({for (final e in _c.entries) e.key: e.value.text});

  /// 套用预设：只覆盖预设里非空的字段，保留已填的光圈快门等。
  void _apply(ShotInfo p) {
    final cur = _read().toJson();
    p.toJson().forEach((k, v) {
      if (v.isNotEmpty) cur[k] = v;
    });
    widget.onChanged(ShotInfo.fromJson(cur));
  }

  Future<void> _savePreset() async {
    final i = _read();
    final name = TextEditingController(text: [i.camera, i.film].where((s) => s.isNotEmpty).join(' + '));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('保存为我的预设'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: '预设名称')),
          const SizedBox(height: 8),
          const Text('会保存机身、镜头、胶卷、ISO；每张不同的光圈、快门、日期不保存。', style: TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    await _store.save(name.text.trim(), ShotInfo(camera: i.camera, lens: i.lens, film: i.film, iso: i.iso));
    await _reload();
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _section(String title, {String? help, Widget? trailing}) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Row(children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          if (help != null)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Tooltip(message: help, child: const Icon(Icons.help_outline, size: 16)),
            ),
          const Spacer(),
          if (trailing != null) trailing,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final on = widget.printInfo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _section('拍摄参数', help: '数码照片自动读取 EXIF，胶片照片在下面手动填写或套用预设。关掉开关时，文字相关的设置都会收起来。'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('在这张照片上印参数'),
          subtitle: Text(widget.hasExif ? '已从 EXIF 读取' : '未读到 EXIF（胶片扫描件请手动填写）'),
          value: on,
          onChanged: widget.onPrintChanged,
        ),
        if (on) ...[
          _section('排版：每行显示什么',
              help: '拖动字段可以换行、调整前后顺序；点字段弹出菜单；× 不显示。\n“左右两侧”位置时，前一半的行在左边，后一半在右边。\n相邻的焦距、光圈、快门、ISO 会合成一段，如 35mm f/8 1/125s ISO400。'),
          CaptionLinesEditor(lines: widget.lines, onChanged: widget.onLinesChanged),
          if (widget.styleControls != null)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: true,
              title: Text('文字样式', style: Theme.of(context).textTheme.titleSmall),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [widget.styleControls!],
            ),
          _section('预设',
              help: '点一下套用到当前照片。内置常见胶卷；“我的预设”是你保存的机身/镜头/胶卷组合，点 × 删除。',
              trailing: TextButton.icon(
                onPressed: _savePreset,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: const Text('保存当前'),
              )),
          if (_mine.isNotEmpty) ...[
            Text('我的预设', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in _mine.entries)
                InputChip(
                  label: Text(e.key),
                  onPressed: () => _apply(e.value),
                  onDeleted: () async {
                    await _store.delete(e.key);
                    await _reload();
                  },
                ),
            ]),
            const SizedBox(height: 8),
          ],
          for (final g in ShotPresetStore.builtInByGroup.entries)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              dense: true,
              initiallyExpanded: g.key == 'C41 彩色负片',
              title: Text('内置胶卷 · ${g.key}', style: Theme.of(context).textTheme.bodySmall),
              children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final e in g.value.entries) ActionChip(label: Text(e.key), onPressed: () => _apply(e.value)),
                ]),
                const SizedBox(height: 8),
              ],
            ),
          _section('参数内容',
              trailing: TextButton(onPressed: widget.onApplyToAll, child: const Text('应用到全部选用照片'))),
          for (final e in _hints.entries)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TextField(
                controller: _c[e.key],
                decoration: InputDecoration(
                  labelText: ShotInfo.fieldLabels[e.key],
                  hintText: e.value,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => widget.onChanged(_read()),
              ),
            ),
        ],
      ],
    );
  }
}
