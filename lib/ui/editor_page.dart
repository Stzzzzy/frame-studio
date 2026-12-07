import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_log.dart';
import '../core/aspect_ratios.dart';
import '../core/collage_templates.dart';
import '../core/exif_caption.dart';
import '../core/export.dart';
import '../core/layout_spec.dart';
import '../core/logo_store.dart';
import '../core/big_image.dart';
import '../core/brand_style.dart';
import '../core/photo_item.dart';
import '../core/renderer.dart';
import '../core/settings.dart';
import 'color_field.dart';
import '../core/shot_info.dart';
import '../core/split.dart';
import '../core/tiff_decode.dart';
import 'photo_tray.dart';
import 'shot_info_panel.dart';

part 'editor_controls.dart';
part 'editor_export.dart';
part 'editor_import.dart';
part 'editor_preview.dart';

/// 后台线程里读取 EXIF（必须是顶层函数）。
Future<ShotInfo?> _readExif(Uint8List bytes) => shotInfoFromExif(bytes);
Future<ShotInfo?> _readExifFile(String path) => shotInfoFromExifFile(path);

enum EditorMode { frame, collage, split }

/// 拼图方式：模板 / 自由网格 / 原比例拼接。
enum CollageKind { template, grid, stack }

/// 预览区背景，避免白色印框和界面混在一起。
enum PreviewBg { dark, black, checker, light }

const _imageExts = {'jpg', 'jpeg', 'png', 'heic', 'heif', 'webp', 'tif', 'tiff', 'bmp'};

class EditorPage extends StatefulWidget {
  const EditorPage({super.key});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  /// 拆分到其他文件里的代码通过它刷新界面。
  void _update(VoidCallback f) => setState(f);

  final _photos = <PhotoItem>[];
  PhotoItem? _current;
  EditorMode _mode = EditorMode.frame;
  AspectPreset _aspect = originalPreset;
  String _aspectGroup = '通用';
  CollageTemplate _template = collageTemplates.firstWhere((t) => t.count > 1);

  // 拼图：每个格子放哪张照片（可在画布上点选交换），以及自由拼图设置。
  List<PhotoItem?> _slotPhotos = [];
  int? _activeSlot; // 拖动交换时高亮的目标格子
  int? _dragSlot; // 正在拖动的格子
  int? _hoverSlot; // 鼠标停在哪个格子上（显示 ×）
  bool _dragOut = false; // 拖出画布：松手即从格子移除
  Offset _dragStartFocus = Offset.zero;
  final _focus = <String, Offset>{}; // 每张照片的裁切位置
  final _zoom = <String, double>{}; // 每张照片在格子里的放大倍数（≥1）
  double _zoomStart = 1;
  double _textScale = 1.0;
  double _corner = 0; // 照片圆角（默认直角）
  double _blur = 1; // 模糊卡片 / 模糊背景的模糊度倍数
  CaptionAlign? _captionAlign;
  CollageKind _kind = CollageKind.template;
  bool get _free => _kind == CollageKind.grid;
  bool _stackVertical = true;
  String _templateCategory = templateCategories.first;
  Map<String, ui.Image> _logos = {};
  bool _openAfterExport = true;

  /// 导出尺寸：false = 原分辨率 PNG；true = 社交媒体（小文件）JPEG，长边 2160。
  bool _social = false;
  double _freeW = 3, _freeH = 4;
  int _freeCols = 3, _freeRows = 3;
  bool _dividers = true;
  Color _dividerColor = const Color(0xFFFFFFFF);
  double _outerBorder = 0; // 拼图外边框（占画布短边比例）
  FrameStyle _frame = FrameStyle.exifBar;
  CaptionPlace _captionPlace = CaptionPlace.below; // 无框时文字位置
  Color? _textColor; // null = 自动
  String _textFont = 'Inter';
  Color _frameColor = const Color(0xFFFFFFFF);
  FitMode _fit = FitMode.crop;
  FillBackground _bg = FillBackground.solid;
  List<List<String>> _lines = ShotInfo.defaultLines;
  Set<String> get _fields => {for (final l in _lines) ...l};
  PreviewBg _previewBg = PreviewBg.dark;
  String? _outDir;
  bool _busy = false;
  bool _dragging = false;

  // 切图
  (int, int) _splitGrid = (3, 3);
  (double, double) _splitCell = (1, 1);
  Offset _splitFocus = Offset.zero;
  double _splitZoom = 1;
  bool _splitOriginal = false; // 原图比例：整张图按行列平均切，不裁切

  /// 实际使用的每张比例：原图比例模式下由原图尺寸和行列算出。
  (double, double) get _cellEff {
    final p = _current;
    if (_splitOriginal && p != null) return (p.origWidth / _splitGrid.$1, p.origHeight / _splitGrid.$2);
    return _splitCell;
  }

  Offset get _focusEff => _splitOriginal ? Offset.zero : _splitFocus;
  double get _zoomEff => _splitOriginal ? 1 : _splitZoom;

  double _gap = 0.01; // 拼图间距（占内容短边比例）
  double _frameWidth = 0.04; // 边框宽度（占画布短边比例）
  int _memCounter = 0;

  List<PhotoItem> get _selected => _photos.where((p) => p.selected).toList();

  @override
  void initState() {
    super.initState();
    AppSettings.outputDir().then((d) => setState(() => _outDir = d));
    AppSettings.captionLines().then((l) => setState(() => _lines = l));
    AppSettings.openAfterExport().then((v) => setState(() => _openAfterExport = v));
    AppSettings.socialExport().then((v) => setState(() => _social = v));
    AppSettings.blurStrength().then((v) => setState(() => _blur = v.clamp(0.0, 1.0)));
    LogoStore.loadAll().then((m) => setState(() => _logos = m)).catchError((_) {});
  }

  // ---------- 版面 ----------

  /// 印框：单张照片。
  LayoutSpec _frameSpec(PhotoItem? p) {
    final info = p != null && p.printInfo && !p.info.isEmpty ? p.info : null;
    final base = LayoutSpec(
      blurStrength: _blur,
      aspect: 1,
      // 原比例，或“完整放进”平台比例：照片保持自身比例居中，多出来的地方直接算作边框（只有一层边，不会框里再套一层留白）。
      contentAspect: (_aspect.isOriginal || _fit == FitMode.fill) && p != null ? p.image.width / p.image.height : null,
      slots: [
        Slot(
          rect: const Rect.fromLTWH(0, 0, 1, 1),
          imagePath: p?.path,
          focus: _focus[p?.path] ?? Offset.zero,
          scale: _fit == FitMode.crop ? _zoom[p?.path] ?? 1 : 1,
        ),
      ],
      fitMode: _fit,
      background: _bg,
      backgroundColor: _frameColor,
      frame: _frame,
      frameWidth: _frameWidth,
      info: info,
      fields: _fields,
      captionLines: _lines,
      cornerRadius: _corner,
      textScale: _textScale,
      captionAlign: _captionAlign,
      captionPlace: _captionPlace,
      textColor: _textColor,
      textFont: _textFont,
    );
    return base.copyWith(aspect: _aspect.isOriginal ? canvasAspectForContent(base) : _aspect.ratio);
  }

  /// 当前拼图模板：自由拼图时按输入的比例和行列生成。
  CollageTemplate get _activeTemplate =>
      _free ? CollageTemplate('自由', _freeCols, _freeRows, _freeW / _freeCols, _freeH / _freeRows) : _template;

  /// 格子数量：原比例拼接时 = 勾选的照片数（最多 12 张）。
  int get _slotCount => _kind == CollageKind.stack ? _selected.length.clamp(1, 12) : _activeTemplate.count;

  /// 拼图：照片按 _slotPhotos 的顺序放进格子，不印参数。
  LayoutSpec _collageSpec() {
    final g = _dividers ? _gap : 0.0;
    if (_kind == CollageKind.stack) {
      _fitSlots(_slotCount);
      final aspects = [for (final p in _slotPhotos) p == null ? 1.0 : p.image.width / p.image.height];
      final layout = stackLayout(aspects, vertical: _stackVertical, gap: g);
      final base = LayoutSpec(
        blurStrength: _blur,
        aspect: 1,
        contentAspect: layout.aspect,
        slots: [
          for (var i = 0; i < layout.rects.length; i++) Slot(rect: layout.rects[i], imagePath: _slotPhotos[i]?.path),
        ],
        fitMode: FitMode.crop,
        backgroundColor: _dividerColor,
        frame: _outerBorder > 0 ? FrameStyle.even : FrameStyle.none,
        frameWidth: _outerBorder,
        gap: g,
      );
      return base.copyWith(aspect: canvasAspectForContent(base));
    }
    final t = _activeTemplate;
    final slots = t.slots(gap: g);
    _fitSlots(t.count);
    final base = LayoutSpec(
      blurStrength: _blur,
      aspect: 1,
      // 自由拼图：格子铺满画布，比例就是输入的比例。
      contentAspect: _free ? null : t.aspectWithGap(g),
      slots: [
        for (var i = 0; i < slots.length; i++)
          Slot(
            rect: slots[i].rect,
            imagePath: _slotPhotos[i]?.path,
            focus: _focus[_slotPhotos[i]?.path] ?? Offset.zero,
            scale: _fit == FitMode.crop ? _zoom[_slotPhotos[i]?.path] ?? 1 : 1,
          ),
      ],
      fitMode: _fit,
      background: _bg,
      backgroundColor: _dividerColor,
      frame: _outerBorder > 0 ? FrameStyle.even : FrameStyle.none,
      frameWidth: _outerBorder,
      gap: g,
    );
    final double aspect = _free ? _freeW / _freeH : (_aspect.isOriginal ? canvasAspectForContent(base) : _aspect.ratio);
    return base.copyWith(aspect: aspect);
  }

  /// 让格子数量和模板一致；新出现的空格按候选区顺序补上还没用过的勾选照片。
  void _fitSlots(int count) {
    if (_slotPhotos.length != count) {
      _slotPhotos = [for (var i = 0; i < count; i++) i < _slotPhotos.length ? _slotPhotos[i] : null];
      if (_activeSlot != null && _activeSlot! >= count) _activeSlot = null;
      _autoFill();
    }
    // 已移除的照片清出格子。
    for (var i = 0; i < _slotPhotos.length; i++) {
      if (_slotPhotos[i] != null && !_photos.contains(_slotPhotos[i])) _slotPhotos[i] = null;
    }
  }

  void _autoFill() {
    final unused = _selected.where((p) => !_slotPhotos.contains(p)).iterator;
    for (var i = 0; i < _slotPhotos.length; i++) {
      if (_slotPhotos[i] == null && unused.moveNext()) _slotPhotos[i] = unused.current;
    }
  }

  /// 候选区点击（拼图模式）：有选中的格子就放进去；否则按点击顺序放进下一个空格，再点一次取出。
  void _trayTapInCollage(PhotoItem p) {
    _fitSlots(_slotCount);
    if (_activeSlot != null) {
      final old = _slotPhotos.indexOf(p);
      if (old >= 0) _slotPhotos[old] = _slotPhotos[_activeSlot!]; // 已在别的格子里就交换
      _slotPhotos[_activeSlot!] = p;
      _activeSlot = null;
      return;
    }
    final idx = _slotPhotos.indexOf(p);
    if (idx >= 0) {
      _slotPhotos[idx] = null;
      return;
    }
    final empty = _slotPhotos.indexOf(null);
    if (empty >= 0) {
      _slotPhotos[empty] = p;
    } else {
      _toast('格子已经放满了：先点一下画布上的格子，再点照片替换');
    }
  }

  // ---------- 画布拖动 ----------
  // 在格子里拖动：调整这张照片的裁切位置；拖出格子到另一个格子上松手：两个格子交换照片。

  PhotoItem? _photoInSlot(int i, bool collage) => collage ? _slotPhotos[i] : _current;

  /// 把照片从拼图格子里拿掉（照片仍在候选区）。
  void _removeFromSlot(int i) {
    if (i < 0 || i >= _slotPhotos.length || _slotPhotos[i] == null) return;
    setState(() {
      _slotPhotos[i] = null;
      if (_activeSlot == i) _activeSlot = null;
    });
  }

  void _panStart(Offset pos, List<Rect> rects, bool collage) {
    final i = rects.indexWhere((r) => r.contains(pos));
    final p = i < 0 ? null : _photoInSlot(i, collage);
    if (p == null) return;
    _dragSlot = i;
    _dragStartFocus = _focus[p.path] ?? Offset.zero;
  }

  /// 设置照片在格子里的放大倍数（1~8 倍，只在“裁切铺满”时有效）。
  void _setZoom(PhotoItem p, double z) {
    if (_fit != FitMode.crop) return;
    setState(() => _zoom[p.path] = z.clamp(1.0, 8.0));
  }

  /// 鼠标滚轮：在格子上滚动缩放这张照片。
  void _wheelZoom(Offset pos, double dy, List<Rect> rects, bool collage) {
    final i = rects.indexWhere((r) => r.contains(pos));
    if (i < 0) return;
    final p = collage ? (i < _slotPhotos.length ? _slotPhotos[i] : null) : _current;
    if (p == null) return;
    _setZoom(p, (_zoom[p.path] ?? 1) * math.exp(-dy / 400));
  }

  void _panUpdate(Offset pos, Offset delta, List<Rect> rects, bool collage, Size box, {bool panOnly = false}) {
    final i = _dragSlot;
    if (i == null) return;
    final p = _photoInSlot(i, collage)!;
    final over = panOnly ? i : (collage ? rects.indexWhere((r) => r.contains(pos)) : i);
    final out = !panOnly && collage && !(Offset.zero & box).inflate(16).contains(pos);
    setState(() {
      _dragOut = out;
      if (out) {
        _activeSlot = null;
        _focus[p.path] = _dragStartFocus;
        return;
      }
      if (collage && over >= 0 && over != i) {
        // 拖到了别的格子上：准备交换，裁切位置恢复。
        _activeSlot = over;
        _focus[p.path] = _dragStartFocus;
        return;
      }
      _activeSlot = null;
      if (_fit != FitMode.crop) return;
      final r = rects[i];
      final w = p.image.width.toDouble(), h = p.image.height.toDouble();
      final scale = math.max(r.width / w, r.height / h) * (_zoom[p.path] ?? 1);
      final overX = w * scale - r.width, overY = h * scale - r.height;
      final f = _focus[p.path] ?? Offset.zero;
      // 往右拖 → 看到照片更左边的部分。
      _focus[p.path] = Offset(
        overX > 1 ? (f.dx - delta.dx / (overX / 2)).clamp(-1.0, 1.0) : 0,
        overY > 1 ? (f.dy - delta.dy / (overY / 2)).clamp(-1.0, 1.0) : 0,
      );
    });
  }

  void _panEnd() {
    setState(() {
      final i = _dragSlot, j = _activeSlot;
      if (i != null && _dragOut && _mode == EditorMode.collage) {
        _slotPhotos[i] = null; // 拖出画布（例如拖回候选区）松手：从格子里拿掉
        _dragOut = false;
        _dragSlot = null;
        _activeSlot = null;
        return;
      }
      _dragOut = false;
      if (i != null && j != null) {
        final a = _slotPhotos[i];
        _slotPhotos[i] = _slotPhotos[j];
        _slotPhotos[j] = a;
      }
      _dragSlot = null;
      _activeSlot = null;
    });
  }

  Map<String, ui.Image> get _imageMap => {..._logos, for (final p in _photos) p.path: p.image};

  // 导入进度：已完成 / 总数，当前文件名。
  int _importTotal = 0, _importDone = 0;
  String _importName = '';
  // 导出进度（0~1），null 表示没在导出。
  double? _exportProgress;
  String _exportLabel = '';

  // ---------- 候选区多选 ----------
  final Set<PhotoItem> _picked = {};
  PhotoItem? _pickAnchor;

  /// 正在进行的导出的取消标记（null 表示没在导出）。
  CancelToken? _cancel;

  // ---------- 界面 ----------

  /// AppBar 下方的进度条：导入显示“x/总数 + 百分比”，导出显示步骤 + 百分比。
  PreferredSizeWidget? _progressBar() {
    final String label;
    final double value;
    if (_exportProgress != null) {
      value = _exportProgress!;
      label = '$_exportLabel  ${(value * 100).round()}%';
    } else if (_importTotal > 0) {
      value = _importDone / _importTotal;
      label =
          '正在导入 ${math.min(_importDone + 1, _importTotal)}/$_importTotal  ${(value * 100).round()}%'
          '${_importName.isEmpty ? '' : '  ·  $_importName'}';
    } else {
      return null;
    }
    return PreferredSize(
      preferredSize: const Size.fromHeight(30),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: value, minHeight: 8),
              ),
            ),
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(label, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis),
            ),
            if (_exportProgress != null && _cancel != null) ...[
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: _cancel!.isCancelled ? null : () => setState(() => _cancel!.cancel()),
                icon: const Icon(Icons.close, size: 16),
                label: Text(_cancel!.isCancelled ? '正在取消…' : '取消导出'),
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_mode == EditorMode.collage) _fitSlots(_slotCount);
    final canExport =
        !_busy &&
        switch (_mode) {
          EditorMode.frame => _selected.isNotEmpty,
          EditorMode.collage => _slotPhotos.any((p) => p != null),
          EditorMode.split => _current != null,
        };
    final outParts = _outDir?.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).toList() ?? const <String>[];
    final String? outName = outParts.isEmpty ? null : outParts.last;

    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (d) {
        setState(() => _dragging = false);
        _addFiles(d.files.map((f) => f.path));
      },
      child: Focus(
        autofocus: true,
        // Delete / Backspace 删除候选区里多选的照片；正在输入文字时不拦截。
        onKeyEvent: (node, e) {
          final key = e.logicalKey;
          if (e is! KeyDownEvent || _isEditingText()) return KeyEventResult.ignored;
          final isDel = key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace;
          final ctrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
          // 拼图：选中了画布上的格子时，Delete 把照片从格子里拿掉（不删候选区的照片）。
          if (isDel &&
              _mode == EditorMode.collage &&
              _activeSlot != null &&
              _activeSlot! < _slotPhotos.length &&
              _slotPhotos[_activeSlot!] != null) {
            _removeFromSlot(_activeSlot!);
            return KeyEventResult.handled;
          }
          if (isDel && _picked.isNotEmpty) {
            _deletePicked();
            return KeyEventResult.handled;
          }
          if (ctrl && key == LogicalKeyboardKey.keyA) {
            setState(
              () => _picked
                ..clear()
                ..addAll(_photos),
            );
            return KeyEventResult.handled;
          }
          if (key == LogicalKeyboardKey.escape && (_picked.isNotEmpty || _activeSlot != null)) {
            setState(() {
              _picked.clear();
              _activeSlot = null;
            });
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          appBar: AppBar(
            title: Row(mainAxisSize: MainAxisSize.min, children: [const Text('Frame Studio')]),
            bottom: _progressBar(),
            actions: [
              SegmentedButton<EditorMode>(
                segments: const [
                  ButtonSegment(value: EditorMode.frame, label: Text('印框'), icon: Icon(Icons.crop_original)),
                  ButtonSegment(value: EditorMode.collage, label: Text('拼图'), icon: Icon(Icons.dashboard_outlined)),
                  ButtonSegment(value: EditorMode.split, label: Text('切图'), icon: Icon(Icons.grid_on)),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() {
                  _mode = s.first;
                  _activeSlot = null;
                }),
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
              PopupMenuButton<String>(
                tooltip: '导出设置（原图 / 社交媒体小文件）',
                icon: const Icon(Icons.more_vert),
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(value: 'orig', checked: !_social, child: const Text('导出原图（原分辨率 PNG，无损）')),
                  CheckedPopupMenuItem(
                    value: 'social',
                    checked: _social,
                    child: const Text('导出社交媒体小文件（长边 $kSocialLongSide 的高质量 JPEG）'),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(value: 'show', child: Text('现在打开输出文件夹')),
                  // 放在最下面，和导出尺寸隔开，避免选尺寸时误点关掉。
                  const PopupMenuDivider(),
                  CheckedPopupMenuItem(value: 'open', checked: _openAfterExport, child: const Text('导出后自动打开文件夹')),
                ],
                onSelected: (v) {
                  if (v == 'orig' || v == 'social') {
                    setState(() => _social = v == 'social');
                    AppSettings.setSocialExport(_social);
                  } else if (v == 'open') {
                    setState(() => _openAfterExport = !_openAfterExport);
                    AppSettings.setOpenAfterExport(_openAfterExport);
                  } else if (_outDir != null) {
                    _openFolder(_outDir!);
                  }
                },
              ),
              const SizedBox(width: 4),
              FilledButton.icon(
                onPressed: canExport ? _export : null,
                icon: _busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_alt),
                label: Text(_social ? '导出（小文件）' : '导出（原分辨率）'),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: _previewArea()),
                    Container(
                      width: 340,
                      decoration: BoxDecoration(
                        border: Border(left: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
                      ),
                      child: switch (_mode) {
                        EditorMode.frame => _frameControls(),
                        EditorMode.collage => _collageControls(),
                        EditorMode.split => _splitControls(),
                      },
                    ),
                  ],
                ),
              ),
              PhotoTray(
                photos: _photos,
                current: _current,
                dragging: _dragging,
                onTap: (p) => setState(() => _trayTap(p)),
                picked: _picked,
                onDeletePicked: _picked.isEmpty ? null : _deletePicked,
                onClearPicked: () => setState(_picked.clear),
                onCheckPicked: (v) => setState(() {
                  for (final p in _picked) {
                    p.selected = v;
                  }
                  _toast(v ? '已勾选 ${_picked.length} 张' : '已取消勾选 ${_picked.length} 张');
                }),
                badgeOf: _mode == EditorMode.collage
                    ? (p) {
                        final i = _slotPhotos.indexOf(p);
                        return i < 0 ? null : i + 1;
                      }
                    : null,
                onToggle: (p) => setState(() => p.selected = !p.selected),
                onRemove: _remove,
                onReorder: (o, n) => setState(() {
                  if (n > o) n--;
                  _photos.insert(n, _photos.removeAt(o));
                }),
                onAdd: _pick,
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isEditingText() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText || ctx.findAncestorStateOfType<EditableTextState>() != null;
  }
}
