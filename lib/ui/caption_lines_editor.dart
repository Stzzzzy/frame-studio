import 'package:flutter/material.dart';

import '../core/shot_info.dart';

/// 拍摄参数排版：每行放哪些字段。
/// 拖动字段到别的行 / 别的字段前面来调整；点字段弹出菜单（iPhone 上也能用）；× 隐藏。
class CaptionLinesEditor extends StatelessWidget {
  const CaptionLinesEditor({super.key, required this.lines, required this.onChanged});

  final List<List<String>> lines;
  final ValueChanged<List<List<String>>> onChanged;

  static const maxLines = 5;

  List<List<String>> _copy() => [for (final l in lines) [...l]];

  /// 把字段 [key] 放到第 [line] 行的 [index] 位置（line == lines.length 表示新起一行；line < 0 表示隐藏）。
  void _move(String key, int line, [int? index]) {
    final v = _copy();
    int? fromLine;
    int? fromIdx;
    for (var i = 0; i < v.length; i++) {
      final j = v[i].indexOf(key);
      if (j >= 0) {
        fromLine = i;
        fromIdx = j;
        v[i].removeAt(j);
      }
    }
    if (line >= 0) {
      if (line >= v.length) {
        v.add([key]);
      } else {
        var at = index ?? v[line].length;
        if (fromLine == line && fromIdx != null && fromIdx < at) at--;
        v[line].insert(at.clamp(0, v[line].length), key);
      }
    }
    v.removeWhere((l) => l.isEmpty);
    onChanged(v);
  }

  Future<void> _menu(BuildContext context, String key, int line, Offset pos) async {
    final v = lines;
    final choice = await showMenu<int>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx, pos.dy),
      items: [
        for (var i = 0; i < v.length; i++)
          if (i != line) PopupMenuItem(value: i, child: Text('移到第 ${i + 1} 行')),
        if (v.length < maxLines) PopupMenuItem(value: v.length, child: const Text('单独起一行')),
        if (v[line].indexOf(key) > 0) const PopupMenuItem(value: -10, child: Text('往前移')),
        if (v[line].indexOf(key) < v[line].length - 1) const PopupMenuItem(value: -11, child: Text('往后移')),
        const PopupMenuItem(value: -1, child: Text('不显示')),
      ],
    );
    if (choice == null) return;
    final idx = v[line].indexOf(key);
    if (choice == -10) {
      _move(key, line, idx - 1);
    } else if (choice == -11) {
      _move(key, line, idx + 2);
    } else {
      _move(key, choice);
    }
  }

  Widget _chip(BuildContext context, String key, int line) {
    final label = ShotInfo.fieldLabels[key] ?? key;
    final chip = Builder(
      builder: (ctx) => InputChip(
        label: Text(label),
        tooltip: '点击：移到别的行；也可以直接拖动',
        onPressed: () {
          final box = ctx.findRenderObject() as RenderBox;
          _menu(context, key, line, box.localToGlobal(box.size.bottomLeft(Offset.zero)));
        },
        onDeleted: () => _move(key, -1),
        deleteButtonTooltipMessage: '不显示',
        visualDensity: VisualDensity.compact,
      ),
    );
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != key,
      onAcceptWithDetails: (d) => _move(d.data, line, lines[line].indexOf(key)),
      builder: (context, cand, _) => Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: cand.isEmpty ? Colors.transparent : Theme.of(context).colorScheme.primary, width: 3)),
        ),
        child: Draggable<String>(
          data: key,
          feedback: Material(color: Colors.transparent, child: Chip(label: Text(label))),
          childWhenDragging: Opacity(opacity: 0.3, child: chip),
          child: chip,
        ),
      ),
    );
  }

  Widget _row(BuildContext context, String title, int line, List<Widget> children) => DragTarget<String>(
        onAcceptWithDetails: (d) => _move(d.data, line),
        builder: (context, cand, _) => Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: cand.isNotEmpty ? Theme.of(context).colorScheme.primary : Theme.of(context).dividerColor,
            ),
          ),
          child: Row(children: [
            SizedBox(width: 52, child: Text(title, style: Theme.of(context).textTheme.bodySmall)),
            Expanded(
              child: Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                ...children,
                if (children.isEmpty)
                  Text('把字段拖到这里', style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final used = {for (final l in lines) ...l};
    final hidden = [for (final k in ShotInfo.fieldLabels.keys) if (!used.contains(k)) k];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < lines.length; i++)
        _row(context, '第 ${i + 1} 行', i, [for (final k in lines[i]) _chip(context, k, i)]),
      if (lines.length < maxLines) _row(context, '新的一行', lines.length, const []),
      _row(context, '不显示', -1, [
        for (final k in hidden)
          Draggable<String>(
            data: k,
            feedback: Material(color: Colors.transparent, child: Chip(label: Text(ShotInfo.fieldLabels[k]!))),
            child: ActionChip(
              avatar: const Icon(Icons.add, size: 16),
              label: Text(ShotInfo.fieldLabels[k]!),
              tooltip: '加到最后一行',
              visualDensity: VisualDensity.compact,
              onPressed: () => _move(k, lines.isEmpty ? 0 : lines.length - 1),
            ),
          ),
      ]),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(onPressed: () => onChanged(ShotInfo.defaultLines), child: const Text('恢复默认排版')),
      ),
    ]);
  }
}
