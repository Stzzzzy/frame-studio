import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/photo_item.dart';

/// 底部候选区：所有导入的照片。点缩略图设为当前照片；勾选决定是否选用；× 移除。
class PhotoTray extends StatelessWidget {
  const PhotoTray({
    super.key,
    required this.photos,
    required this.current,
    required this.onTap,
    required this.onToggle,
    required this.onRemove,
    required this.onReorder,
    required this.onAdd,
    this.dragging = false,
    this.badgeOf,
    this.picked = const {},
    this.onDeletePicked,
    this.onClearPicked,
    this.onCheckPicked,
  });

  /// 把多选中的照片批量勾选（true）/ 取消勾选（false）。
  final ValueChanged<bool>? onCheckPicked;

  /// Ctrl / Shift 多选中的照片。
  final Set<PhotoItem> picked;
  final VoidCallback? onDeletePicked;
  final VoidCallback? onClearPicked;

  final List<PhotoItem> photos;
  final PhotoItem? current;
  final ValueChanged<PhotoItem> onTap;
  final ValueChanged<PhotoItem> onToggle;
  final ValueChanged<PhotoItem> onRemove;
  final void Function(int oldIndex, int newIndex) onReorder;
  final VoidCallback onAdd;
  final bool dragging;

  /// 拼图模式下显示照片在第几格。
  final int? Function(PhotoItem)? badgeOf;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 132,
      decoration: BoxDecoration(
        color: dragging ? scheme.primaryContainer : scheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: photos.isEmpty
          ? Center(
              child: TextButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('把照片拖到这里，或点击导入'),
              ),
            )
          : Row(
              children: [
                Expanded(
                  child: _TrayScroller(
                    builder: (controller) => ListView.builder(
                      controller: controller,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 14), // 底部给滚动条留位置
                      itemCount: photos.length,
                      itemBuilder: (context, i) {
                        final p = photos[i];
                        final isCur = identical(p, current);
                        final tile = Opacity(
                          opacity: p.selected ? 1 : 0.4,
                          child: Container(
                            width: 112,
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: picked.contains(p)
                                    ? scheme.tertiary
                                    : (isCur ? scheme.primary : Colors.transparent),
                                width: 3,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(3),
                                  child: RawImage(image: p.thumb, fit: BoxFit.cover),
                                ),
                                if (picked.contains(p)) ColoredBox(color: scheme.tertiary.withValues(alpha: 0.25)),
                                Positioned(
                                  left: 0,
                                  top: 0,
                                  child: Checkbox(value: p.selected, onChanged: (_) => onToggle(p)),
                                ),
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: IconButton.filledTonal(
                                    iconSize: 14,
                                    visualDensity: VisualDensity.compact,
                                    tooltip: '从候选区移除',
                                    onPressed: () => onRemove(p),
                                    icon: const Icon(Icons.close),
                                  ),
                                ),
                                if (badgeOf?.call(p) case final n?)
                                  Positioned(
                                    right: 6,
                                    bottom: 4,
                                    child: CircleAvatar(
                                      radius: 12,
                                      backgroundColor: scheme.primary,
                                      child: Text('$n', style: TextStyle(fontSize: 12, color: scheme.onPrimary)),
                                    ),
                                  ),
                                if (!p.printInfo)
                                  const Positioned(
                                    left: 6,
                                    bottom: 4,
                                    child: Tooltip(
                                      message: '不印参数',
                                      child: Icon(Icons.text_fields_outlined, size: 16, color: Colors.white70),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                        // 拖到画布的格子里放照片；拖到另一张缩略图上调整顺序。
                        return Padding(
                          key: ValueKey(p.path),
                          padding: const EdgeInsets.only(right: 8),
                          child: DragTarget<PhotoItem>(
                            onWillAcceptWithDetails: (d) => !identical(d.data, p),
                            onAcceptWithDetails: (d) {
                              final o = photos.indexOf(d.data);
                              onReorder(o, i > o ? i + 1 : i);
                            },
                            builder: (context, cand, _) => Draggable<PhotoItem>(
                              data: p,
                              dragAnchorStrategy: pointerDragAnchorStrategy,
                              feedback: Opacity(
                                opacity: 0.85,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: SizedBox(
                                    width: 90,
                                    height: 68,
                                    child: RawImage(image: p.thumb, fit: BoxFit.cover),
                                  ),
                                ),
                              ),
                              childWhenDragging: Opacity(opacity: 0.3, child: tile),
                              child: GestureDetector(
                                onTap: () => onTap(p),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    border: cand.isNotEmpty
                                        ? Border(left: BorderSide(color: scheme.primary, width: 3))
                                        : null,
                                  ),
                                  child: tile,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (picked.length > 1 || (picked.isNotEmpty && onDeletePicked != null))
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('已选 ${picked.length} 张', style: const TextStyle(fontSize: 12)),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _miniBtn(Icons.check_box_outlined, '勾选', () => onCheckPicked?.call(true)),
                            _miniBtn(Icons.check_box_outline_blank, '不勾选', () => onCheckPicked?.call(false)),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _miniBtn(Icons.delete_outline, '删除', onDeletePicked),
                            _miniBtn(Icons.deselect, '取消选择', onClearPicked),
                          ],
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Tooltip(
                    message: '导入更多\n点击选中，Ctrl 点击多选，Shift 点击连选，Ctrl+A 全选，Esc 取消选择\n多选后可批量勾选 / 不勾选 / 删除',
                    child: IconButton.outlined(onPressed: onAdd, icon: const Icon(Icons.add)),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _miniBtn(IconData icon, String label, VoidCallback? onTap) => TextButton.icon(
    onPressed: onTap,
    style: TextButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      minimumSize: const Size(0, 30),
      textStyle: const TextStyle(fontSize: 12),
    ),
    icon: Icon(icon, size: 16),
    label: Text(label),
  );
}

/// 横向候选区的滚动：一直显示可拖动的滚动条；鼠标滚轮（上下滚）也能左右翻。
class _TrayScroller extends StatefulWidget {
  const _TrayScroller({required this.builder});
  final Widget Function(ScrollController controller) builder;

  @override
  State<_TrayScroller> createState() => _TrayScrollerState();
}

class _TrayScrollerState extends State<_TrayScroller> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_controller.hasClients) return;
    // 触控板横向滑动由列表自己处理；只把鼠标上下滚轮转换成左右滚动。
    if (e.scrollDelta.dy == 0 || e.scrollDelta.dx.abs() > e.scrollDelta.dy.abs()) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      final pos = _controller.position;
      final target = (pos.pixels + e.scrollDelta.dy * 1.5).clamp(pos.minScrollExtent, pos.maxScrollExtent);
      _controller.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onSignal,
      child: Scrollbar(
        controller: _controller,
        thumbVisibility: true,
        interactive: true,
        child: ScrollConfiguration(
          // 已经自己加了滚动条，不要再叠一条默认的。
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: widget.builder(_controller),
        ),
      ),
    );
  }
}
