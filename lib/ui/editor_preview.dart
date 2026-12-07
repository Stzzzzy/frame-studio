part of 'editor_page.dart';

/// 编辑页：中间的预览区。
extension _PreviewPart on _EditorPageState {
  Widget _previewArea() {
    final bgColor = switch (_previewBg) {
      PreviewBg.dark => const Color(0xFF2B2B2E),
      PreviewBg.black => Colors.black,
      PreviewBg.checker => const Color(0xFF3A3A3A),
      PreviewBg.light => const Color(0xFFE6E6E6),
    };
    Widget content;
    if (_mode == EditorMode.split) {
      content = _current == null
          ? const Text('在候选区选一张照片来切图', style: TextStyle(color: Colors.white54))
          : _splitPreview(_current!.image);
    } else if (_photos.isEmpty) {
      content = const Text('把照片拖进窗口，或点下方候选区导入', style: TextStyle(color: Colors.white54));
    } else {
      final collage = _mode == EditorMode.collage;
      final spec = collage ? _collageSpec() : _frameSpec(_current);
      content = AspectRatio(
        aspectRatio: spec.aspect,
        child: DecoratedBox(
          decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 16)]),
          child: LayoutBuilder(
            builder: (context, box) {
              final rects = slotRects(box.biggest, spec);
              return DragTarget<PhotoItem>(
                // 从候选区拖照片到画布：拼图放进对应格子，印框则切换当前照片。
                onAcceptWithDetails: (d) {
                  final rb = context.findRenderObject() as RenderBox;
                  final local = rb.globalToLocal(d.offset);
                  _update(() {
                    if (!collage) {
                      _current = d.data;
                      return;
                    }
                    final i = rects.indexWhere((r) => r.contains(local));
                    if (i < 0) return;
                    _fitSlots(rects.length);
                    final old = _slotPhotos.indexOf(d.data);
                    if (old >= 0) _slotPhotos[old] = _slotPhotos[i];
                    _slotPhotos[i] = d.data;
                    _activeSlot = null;
                  });
                },
                builder: (context, cand, _) => Listener(
                  onPointerSignal: (e) {
                    if (e is PointerScrollEvent) _wheelZoom(e.localPosition, e.scrollDelta.dy, rects, collage);
                  },
                  child: MouseRegion(
                    cursor: _fit == FitMode.crop || collage ? SystemMouseCursors.grab : MouseCursor.defer,
                    onHover: collage
                        ? (e) {
                            final i = rects.indexWhere((r) => r.contains(e.localPosition));
                            if (i != _hoverSlot) _update(() => _hoverSlot = i < 0 ? null : i);
                          }
                        : null,
                    onExit: collage ? (_) => _update(() => _hoverSlot = null) : null,
                    child: GestureDetector(
                      // 单指 / 鼠标拖动：调整裁切位置或交换格子；双指捏合 / 触控板缩放：放大缩小格子里的照片。
                      onScaleStart: (d) {
                        _panStart(d.localFocalPoint, rects, collage);
                        final p = _dragSlot == null ? null : _photoInSlot(_dragSlot!, collage);
                        _zoomStart = p == null ? 1 : _zoom[p.path] ?? 1;
                      },
                      onScaleUpdate: (d) {
                        if (d.scale != 1.0 && _dragSlot != null) {
                          final p = _photoInSlot(_dragSlot!, collage);
                          if (p != null) _setZoom(p, _zoomStart * d.scale);
                          _panUpdate(d.localFocalPoint, d.focalPointDelta, rects, collage, box.biggest, panOnly: true);
                        } else {
                          _panUpdate(d.localFocalPoint, d.focalPointDelta, rects, collage, box.biggest);
                        }
                      },
                      onScaleEnd: (_) => _panEnd(),
                      // 点一下格子：选中（再点候选区照片放进去，或按 Delete 拿掉）；再点一下取消。
                      onTapUp: collage
                          ? (d) {
                              final i = rects.indexWhere((r) => r.contains(d.localPosition));
                              _update(() => _activeSlot = i < 0 || i == _activeSlot ? null : i);
                            }
                          : null,
                      // 右键 / 长按（iPhone）：从格子里拿掉。
                      onSecondaryTapUp: collage
                          ? (d) => _removeFromSlot(rects.indexWhere((r) => r.contains(d.localPosition)))
                          : null,
                      onLongPressStart: collage && Platform.isIOS
                          ? (d) => _removeFromSlot(rects.indexWhere((r) => r.contains(d.localPosition)))
                          : null,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          CustomPaint(
                            painter: _Preview(spec, _imageMap),
                            foregroundPainter: collage
                                ? _SlotOverlay(rects, _activeSlot, _dragOut ? _dragSlot : null)
                                : null,
                            size: box.biggest,
                          ),
                          // 鼠标停在格子上 / 选中格子时，右上角显示 ×。
                          if (collage)
                            for (final i in {?_hoverSlot, ?_activeSlot})
                              if (i < rects.length && i < _slotPhotos.length && _slotPhotos[i] != null)
                                Positioned(
                                  left: rects[i].right - 30,
                                  top: rects[i].top + 4,
                                  child: Tooltip(
                                    message: '从格子里拿掉（照片仍在候选区）',
                                    child: Material(
                                      color: const Color(0xCC000000),
                                      shape: const CircleBorder(),
                                      child: InkWell(
                                        customBorder: const CircleBorder(),
                                        onTap: () => _removeFromSlot(i),
                                        child: const Padding(
                                          padding: EdgeInsets.all(4),
                                          child: Icon(Icons.close, size: 16, color: Colors.white),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _previewBg == PreviewBg.checker ? _CheckerPainter() : null,
            child: ColoredBox(color: _previewBg == PreviewBg.checker ? Colors.transparent : bgColor),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Center(child: content),
          ),
        ),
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
            onSelectionChanged: (s) => _update(() => _previewBg = s.first),
          ),
        ),
      ],
    );
  }

  Widget _splitPreview(ui.Image img) {
    final aspect = _splitGrid.$1 * _cellEff.$1 / (_splitGrid.$2 * _cellEff.$2);
    return AspectRatio(
      aspectRatio: img.width / img.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final view = box.biggest;
          final crop = cropRectFor(view, aspect, _focusEff, _zoomEff);
          return MouseRegion(
            cursor: SystemMouseCursors.move,
            child: GestureDetector(
              // 拖动移动裁切框
              onPanUpdate: (d) {
                if (_splitOriginal) return;
                final freeX = (view.width - crop.width) / 2, freeY = (view.height - crop.height) / 2;
                _update(() {
                  _splitFocus = Offset(
                    freeX > 0 ? (_splitFocus.dx + d.delta.dx / freeX).clamp(-1.0, 1.0) : 0,
                    freeY > 0 ? (_splitFocus.dy + d.delta.dy / freeY).clamp(-1.0, 1.0) : 0,
                  );
                });
              },
              child: Listener(
                // 滚轮缩放裁切框
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent && !_splitOriginal) {
                    _update(() => _splitZoom = (_splitZoom - e.scrollDelta.dy / 1000).clamp(0.2, 1.0));
                  }
                },
                child: CustomPaint(painter: _SplitPreview(img, _splitGrid, crop)),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _chips<T>(String title, List<(T, String)> items, T selected, ValueChanged<T> onTap, {String? help}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty)
            Row(
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                if (help != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Tooltip(message: help, child: const Icon(Icons.help_outline, size: 16)),
                  ),
              ],
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (v, label) in items)
                ChoiceChip(label: Text(label), selected: v == selected, onSelected: (_) => _update(() => onTap(v))),
            ],
          ),
        ],
      ),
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

/// 拼图格子编号和选中高亮（只在预览显示，不会导出）。
class _SlotOverlay extends CustomPainter {
  _SlotOverlay(this.rects, this.active, [this.removing]);
  final List<Rect> rects;
  final int? active;
  final int? removing; // 拖出画布、松手就会拿掉的格子

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < rects.length; i++) {
      final r = rects[i];
      if (i == removing) {
        canvas.drawRect(r, Paint()..color = const Color(0x66D03030));
      }
      if (i == active) {
        canvas.drawRect(
          r.deflate(1.5),
          Paint()
            ..color = const Color(0xFFE0A050)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
        canvas.drawRect(r, Paint()..color = const Color(0x33E0A050));
      }
      final radius = (r.shortestSide * 0.12).clamp(9.0, 16.0);
      final c = r.topLeft + Offset(radius + 6, radius + 6);
      canvas.drawCircle(c, radius, Paint()..color = const Color(0xCC000000));
      final tp = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: TextStyle(color: Colors.white, fontSize: radius * 1.1, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _SlotOverlay old) => true;
}

/// 模板小卡片：画出格子排布 + 名称。
class _TemplateCard extends StatelessWidget {
  const _TemplateCard({required this.template, required this.selected, required this.onTap});
  final CollageTemplate template;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 92,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
          color: selected ? scheme.primaryContainer.withValues(alpha: 0.3) : null,
        ),
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: Center(
                child: AspectRatio(
                  aspectRatio: template.aspectWithGap(0.04),
                  child: CustomPaint(painter: _TemplateIcon(template, scheme.onSurfaceVariant)),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(template.label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

class _TemplateIcon extends CustomPainter {
  _TemplateIcon(this.t, this.color);
  final CollageTemplate t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withValues(alpha: 0.6);
    for (final s in t.slots(gap: 0.04)) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            s.rect.left * size.width,
            s.rect.top * size.height,
            s.rect.width * size.width,
            s.rect.height * size.height,
          ),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TemplateIcon old) => false;
}
