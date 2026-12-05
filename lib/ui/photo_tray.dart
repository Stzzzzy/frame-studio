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
  });

  final List<PhotoItem> photos;
  final PhotoItem? current;
  final ValueChanged<PhotoItem> onTap;
  final ValueChanged<PhotoItem> onToggle;
  final ValueChanged<PhotoItem> onRemove;
  final void Function(int oldIndex, int newIndex) onReorder;
  final VoidCallback onAdd;
  final bool dragging;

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
          : Row(children: [
              Expanded(
                child: ReorderableListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.all(8),
                  buildDefaultDragHandles: false,
                  itemCount: photos.length,
                  onReorder: onReorder,
                  itemBuilder: (context, i) {
                    final p = photos[i];
                    final isCur = identical(p, current);
                    return ReorderableDragStartListener(
                      key: ValueKey(p.path),
                      index: i,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () => onTap(p),
                          child: Opacity(
                            opacity: p.selected ? 1 : 0.4,
                            child: Container(
                              width: 112,
                              decoration: BoxDecoration(
                                border: Border.all(color: isCur ? scheme.primary : Colors.transparent, width: 3),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Stack(fit: StackFit.expand, children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(3),
                                  child: RawImage(image: p.thumb, fit: BoxFit.cover),
                                ),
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
                                if (!p.printInfo)
                                  const Positioned(
                                    left: 6,
                                    bottom: 4,
                                    child: Tooltip(message: '不印参数', child: Icon(Icons.text_fields_outlined, size: 16, color: Colors.white70)),
                                  ),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: IconButton.outlined(onPressed: onAdd, icon: const Icon(Icons.add), tooltip: '导入更多'),
              ),
            ]),
    );
  }
}
