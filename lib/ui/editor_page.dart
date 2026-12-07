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
    LogoStore.loadAll().then((m) => setState(() => _logos = m)).catchError((_) {});
  }

  // ---------- 版面 ----------

  /// 印框：单张照片。
  LayoutSpec _frameSpec(PhotoItem? p) {
    final info = p != null && p.printInfo && !p.info.isEmpty ? p.info : null;
    final base = LayoutSpec(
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
  CollageTemplate get _activeTemplate => _free
      ? CollageTemplate('自由', _freeCols, _freeRows, _freeW / _freeCols, _freeH / _freeRows)
      : _template;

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
    final double aspect = _free
        ? _freeW / _freeH
        : (_aspect.isOriginal ? canvasAspectForContent(base) : _aspect.ratio);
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

  // ---------- 导入 / 候选区 ----------

  // 导入进度：已完成 / 总数，当前文件名。
  int _importTotal = 0, _importDone = 0;
  String _importName = '';
  // 导出进度（0~1），null 表示没在导出。
  double? _exportProgress;
  String _exportLabel = '';

  void _setExport(double v, String label) {
    if (!mounted) return;
    setState(() {
      _exportProgress = v.clamp(0.0, 1.0);
      _exportLabel = label;
    });
  }

  Future<void> _addFiles(Iterable<String> paths) async {
    final todo = paths
        .where((p) => _imageExts.contains(p.split('.').last.toLowerCase()) && !_photos.any((x) => x.path == p))
        .toList();
    if (todo.isEmpty) return;
    setState(() => _importTotal += todo.length);
    // 先让出一帧，让文件选择框立刻关闭、界面显示“正在导入”，再开始解码。
    await Future<void>.delayed(const Duration(milliseconds: 50));
    for (final path in todo) {
      if (mounted) setState(() => _importName = path.split(RegExp(r'[\\/]')).last);
      try {
        final tiff = isTiff(path);
        // TIFF 可能有 1 GB：不在界面线程整份读进内存，解码和 EXIF 都在后台按需读文件。
        final bytes = tiff ? Uint8List(0) : await File(path).readAsBytes();
        // 读 EXIF 在后台线程进行，和下面的解码同时跑，不用先等它。
        // 用顶层函数，避免把界面对象带进后台线程（之前因此导致所有照片打开失败）。
        // JPEG 的 EXIF 在文件开头，只交前 1 MB；TIFF 的参数可能在任意位置，后台直接按位置读文件。
        final exifFuture = (tiff
                ? compute(_readExifFile, path)
                : compute(_readExif,
                    Uint8List.fromList(bytes.length > 1 << 20 ? Uint8List.sublistView(bytes, 0, 1 << 20) : bytes)))
            .then<ShotInfo?>((v) => v, onError: (_) => null); // 读不到 EXIF 不影响导入
        final ui.Image image, thumb;
        final int origW, origH;
        final bool big;
        int bits = 8;
        if (tiff) {
          // TIFF（含 16 位扫描件）：后台解码。
          final t = await decodeTiffFile(path, maxSide: kPreviewSide);
          image = t.image;
          thumb = t.thumb;
          origW = t.origWidth;
          origH = t.origHeight;
          bits = t.bitsPerChannel;
          big = origW != image.width;
        } else {
          final size = await encodedSize(bytes);
          big = needsPreviewDownscale(size.width, size.height);
          // 普通图按原始像素解码；超大长图（超过显卡上限）用长边 8192 的缩小版预览，切图导出时再回到原文件按全分辨率切。
          image = (await (await ui.instantiateImageCodec(
            bytes,
            targetWidth: big && size.width >= size.height ? kPreviewSide : null,
            targetHeight: big && size.height > size.width ? kPreviewSide : null,
          ))
                  .getNextFrame())
              .image;
          // 缩略图直接用已经解码好的图缩小（显卡几毫秒），不再把整张照片重新解码一遍。
          thumb = await _thumbOf(image);
          final origLong = math.max(size.width, size.height), decLong = math.max(image.width, image.height);
          final k = big ? origLong / decLong : 1.0;
          origW = (image.width * k).round();
          origH = (image.height * k).round();
        }
        final exif = await exifFuture;
        final item = PhotoItem(
          path: path,
          image: image,
          thumb: thumb,
          info: exif ?? const ShotInfo(),
          hasExif: exif != null,
          origWidth: origW,
          origHeight: origH,
        );
        if (bits > 8) {
          _toast('${item.name} 是 $bits 位 TIFF：预览、印框、拼图按 8 位处理；切图导出保留 $bits 位（16 位 PNG）。');
        }
        if (big) {
          _toast('${item.name} 是 ${item.origWidth}×${item.origHeight} 的超大图：预览用缩小版；切图会按原图全分辨率导出，印框/拼图用缩小版（长边 $kPreviewSide）。');
        }
        // 没有 EXIF 的（胶片扫描件）默认沿用上一张手动填写的机身/镜头/胶卷。
        if (exif == null && _current != null && !_current!.hasExif) {
          final c = _current!.info;
          item.info = ShotInfo(camera: c.camera, lens: c.lens, film: c.film, iso: c.iso);
        }
        if (!mounted) return;
        setState(() {
          _photos.add(item);
          _current ??= item;
          _importDone++;
        });
      } catch (e, st) {
        if (mounted) setState(() => _importDone++);
        final log = await AppLog.error('导入失败：$path', e, st);
        _toast('无法打开 ${path.split(RegExp(r'[\\/]')).last}：$e${log == null ? '' : '（详情见日志 $log）'}');
      }
    }
    if (mounted && _importDone >= _importTotal) {
      setState(() {
        _importTotal = 0;
        _importDone = 0;
      });
    }
  }

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: _imageExts.toList(),
      allowMultiple: true,
    );
    if (res != null) await _addFiles(res.files.map((f) => f.path).whereType<String>());
  }

  // ---------- 候选区多选 ----------
  final Set<PhotoItem> _picked = {};
  PhotoItem? _pickAnchor;

  /// 普通点击：选中这一张（并照常设为当前 / 放进拼图）；Ctrl（Mac 为 Cmd）点击：加选/取消；Shift 点击：从上次点的那张连选到这张。
  void _trayTap(PhotoItem p) {
    final kb = HardwareKeyboard.instance;
    final ctrl = kb.isControlPressed || kb.isMetaPressed;
    if (kb.isShiftPressed && _pickAnchor != null && _photos.contains(_pickAnchor)) {
      final a = _photos.indexOf(_pickAnchor!), b = _photos.indexOf(p);
      if (!ctrl) _picked.clear();
      _picked.addAll(_photos.sublist(math.min(a, b), math.max(a, b) + 1));
      return;
    }
    if (ctrl) {
      _picked.contains(p) ? _picked.remove(p) : _picked.add(p);
      _pickAnchor = p;
      return;
    }
    _picked
      ..clear()
      ..add(p);
    _pickAnchor = p;
    _current = p;
    if (_mode == EditorMode.collage) _trayTapInCollage(p);
  }

  void _deletePicked() {
    if (_picked.isEmpty) return;
    setState(() {
      final n = _picked.length;
      _photos.removeWhere(_picked.contains);
      for (var i = 0; i < _slotPhotos.length; i++) {
        if (_picked.contains(_slotPhotos[i])) _slotPhotos[i] = null;
      }
      if (_current != null && _picked.contains(_current)) _current = _photos.isEmpty ? null : _photos.first;
      _picked.clear();
      _pickAnchor = null;
      _toast('已从候选区删除 $n 张（原文件不受影响）');
    });
  }

  void _remove(PhotoItem p) => setState(() {
        _picked.remove(p);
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
    final ext = _social ? 'jpg' : 'png';
    var path = '$dir$sep$base.$ext';
    var n = 2;
    while (File(path).existsSync()) {
      path = '$dir$sep${base}_$n.$ext';
      n++;
    }
    return path;
  }

  /// 保存切出来的一块：原分辨率 PNG，或社交媒体 JPEG。
  Future<void> _saveTile(ui.Image img, String path) async {
    if (!_social) return _savePng(img, path);
    final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    final px = raw?.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes);
    if (px == null || isBlankRgba(px)) {
      throw ExportError('渲染结果是空白（${img.width}×${img.height}），显卡没有画出任何内容，没有保存。');
    }
    await File(path).writeAsBytes(await encodeSocialJpeg(px, img.width, img.height));
  }

  Future<void> _savePng(ui.Image img, String path) async {
    // PNG 无损；导出像素按原图计算。先确认显卡真的画出了内容，不保存空白（黑）图。
    final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (raw == null || isBlankRgba(raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes))) {
      throw ExportError('渲染结果是空白（${img.width}×${img.height}），显卡没有画出任何内容，没有保存。');
    }
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw ExportError('PNG 编码失败（${img.width}×${img.height}）。');
    await File(path).writeAsBytes(png.buffer.asUint8List());
  }

  /// 正在进行的导出的取消标记（null 表示没在导出）。
  CancelToken? _cancel;

  /// 出错时弹窗显示具体错误，并写进日志文件。
  Future<void> _showError(String title, Object e, StackTrace st) async {
    final logPath = await AppLog.error(title, e, st);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SelectableText('$e${logPath == null ? '' : '\n\n详细信息已写入日志：\n$logPath'}'),
        actions: [
          if (logPath != null)
            TextButton(
              onPressed: () => Process.run('explorer.exe', ['/select,', logPath]),
              child: const Text('打开日志位置'),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
        ],
      ),
    );
  }

  Future<void> _export() async {
    final dir = await _ensureOutDir();
    if (dir == null) return;
    final cancel = CancelToken();
    setState(() {
      _busy = true;
      _cancel = cancel;
    });
    var done = '';
    final written = <String>[]; // 这次导出已写好的文件
    var placeholders = <String>[]; // CPU 切图先占位的文件
    try {
      if (_mode == EditorMode.split) {
        final p = _current!;
        final tile = _tileSize(p);
        final n = _splitGrid.$1 * _splitGrid.$2;
        // 按朋友圈顺序编号：从左到右、从上到下。
        final names = [for (var i = 0; i < n; i++) '${p.baseName}_${(i + 1).toString().padLeft(2, '0')}'];
        if (_useCpuSplit(p)) {
          // 超大图：后台线程按原文件全分辨率切，不受显卡尺寸限制。
          _toast('正在按原图全分辨率切图（${p.origWidth}×${p.origHeight}），大图需要一些时间…');
          final paths = <String>[];
          for (final name in names) {
            final path = _uniquePath(dir, name);
            paths.add(path);
            File(path).createSync(); // 先占位，避免重名
          }
          placeholders = paths;
          _setExport(0, '正在读取原图');
          await splitFileCpu(_splitTask(p, outPaths: paths, social: _social), cancel: cancel, onProgress: (v) {
            final k = v <= 0.3 ? 0 : ((v - 0.3) / 0.7 * n).round();
            _setExport(v, v < 0.3 ? '正在读取原图' : '正在切图 $k/$n');
          });
        } else {
          _setExport(0, '正在切图');
          final tiles = await splitImage(p.image, _splitGrid.$1, _splitGrid.$2,
              cellW: _cellEff.$1, cellH: _cellEff.$2, focus: _focusEff, zoom: _zoomEff);
          for (var i = 0; i < tiles.length; i++) {
            cancel.check();
            _setExport(0.1 + 0.9 * i / tiles.length, '正在保存 ${i + 1}/${tiles.length}');
            final path = _uniquePath(dir, names[i]);
            await _saveTile(tiles[i], path);
            written.add(path);
          }
        }
        done = _social ? '已导出 $n 张（社交媒体小文件，长边不超过 $kSocialLongSide）到 $dir' : '已导出 $n 张（每张 ${tile.width}×${tile.height}）到 $dir';
      } else if (_mode == EditorMode.frame) {
        // 印框：每张勾选的照片各自加框导出（批量）。
        // 同时导出 2 张：一张在显卡上渲染时，另一张在后台压缩、写盘（实测快约 30%；3 张会占用过多内存）。
        final list = _selected;
        final prog = List<double>.filled(list.length, 0);
        var finished = 0;
        void report() => _setExport(prog.fold<double>(0, (a, b) => a + b) / list.length,
            '正在导出 ${math.min(finished + 1, list.length)}/${list.length}');
        await runPool(list.length, 2, (i) async {
          cancel.check();
          final p = list[i];
          // 先同步占好文件名，避免两张同名照片同时导出时写到同一个文件。
          final path = _uniquePath(dir, '${p.baseName}_frame');
          File(path).createSync();
          placeholders.add(path);
          final out = await renderLayoutImage(_frameSpec(p), _imageMap, social: _social, cancel: cancel,
              onProgress: (v) {
            prog[i] = v;
            report();
          });
          await File(path).writeAsBytes(out.bytes);
          placeholders.remove(path);
          written.add(path);
          finished++;
          report();
        });
        done = '已导出 ${list.length} 张到 $dir';
      } else {
        _setExport(0, '正在导出拼图');
        final out = await renderLayoutImage(_collageSpec(), _imageMap,
            social: _social, cancel: cancel, onProgress: (v) => _setExport(v, v < 0.65 ? '正在渲染拼图' : '正在保存拼图'));
        final path = _uniquePath(dir, 'collage_${DateTime.now().millisecondsSinceEpoch}');
        await File(path).writeAsBytes(out.bytes);
        written.add(path);
        done = '已导出拼图 ${out.width}×${out.height} 到 $dir';
      }
      if (_openAfterExport) {
        _toast(done);
        await _openFolder(dir, select: written.isNotEmpty ? written.first : (placeholders.isNotEmpty ? placeholders.first : null));
      } else {
        _toast('$done\n（“导出后自动打开文件夹”已关闭，可在导出按钮左边的 ⋮ 菜单里打开）');
      }
    } on ExportCancelled {
      // 删掉还没写完的占位文件；已经写好的保留。
      for (final f in placeholders) {
        final file = File(f);
        if (file.existsSync() && file.lengthSync() == 0) file.deleteSync();
      }
      _toast(written.isEmpty ? '已取消导出' : '已取消导出（已完成的 ${written.length} 张保留在 $dir）');
    } catch (e, st) {
      for (final f in placeholders) {
        final file = File(f);
        if (file.existsSync() && file.lengthSync() == 0) file.deleteSync();
      }
      await _showError('导出失败', e, st);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _cancel = null;
          _exportProgress = null;
        });
      }
    }
  }

  /// 切出来每块的像素尺寸（按原图）。
  ({int width, int height}) _tileSize(PhotoItem p) {
    final crop = cropRectFor(Size(p.origWidth.toDouble(), p.origHeight.toDouble()),
        _splitGrid.$1 * _cellEff.$1 / (_splitGrid.$2 * _cellEff.$2), _focusEff, _zoomEff);
    return (width: (crop.width / _splitGrid.$1).round(), height: (crop.height / _splitGrid.$2).round());
  }

  /// 超大图（预览是缩小版）或切出的块超过显卡上限时，用 CPU 按原文件切。
  bool _useCpuSplit(PhotoItem p) {
    if (!p.isFile || !cpuSplitSupported(p.path)) return false;
    if (isTiff(p.path)) return true; // TIFF 一律按原文件切，保留 16 位
    final t = _tileSize(p);
    return p.downscaled || t.width > kMaxGpuSide || t.height > kMaxGpuSide;
  }

  SplitTask _splitTask(PhotoItem p, {List<String>? outPaths, bool social = false}) => SplitTask(
        path: p.path,
        cols: _splitGrid.$1,
        rows: _splitGrid.$2,
        cellW: _cellEff.$1,
        cellH: _cellEff.$2,
        focusX: _focusEff.dx,
        focusY: _focusEff.dy,
        zoom: _zoomEff,
        outPaths: outPaths,
        social: social,
      );

  /// 裁切/切图结果直接放进候选区，可再用来拼图或加框，不用导出再导入。
  Future<void> _splitToTray() async {
    final src = _current!;
    setState(() => _busy = true);
    try {
      final List<ui.Image> tiles;
      if (_useCpuSplit(src)) {
        final n = _splitGrid.$1 * _splitGrid.$2;
        _setExport(0, '正在读取原图');
        final pngs = await splitFileCpu(_splitTask(src), onProgress: (v) {
          final k = v <= 0.3 ? 0 : ((v - 0.3) / 0.7 * n).round();
          _setExport(v, v < 0.3 ? '正在读取原图' : '正在切图 $k/$n');
        });
        tiles = [];
        for (final b in pngs) {
          final sz = await encodedSize(b);
          final big = needsPreviewDownscale(sz.width, sz.height);
          tiles.add((await (await ui.instantiateImageCodec(
            b,
            targetWidth: big && sz.width >= sz.height ? kPreviewSide : null,
            targetHeight: big && sz.height > sz.width ? kPreviewSide : null,
          ))
                  .getNextFrame())
              .image);
        }
      } else {
        tiles = await splitImage(src.image, _splitGrid.$1, _splitGrid.$2,
            cellW: _cellEff.$1, cellH: _cellEff.$2, focus: _focusEff, zoom: _zoomEff);
      }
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
    } catch (e, st) {
      await _showError('切图失败', e, st);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _exportProgress = null;
        });
      }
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

  /// 用系统文件管理器打开文件夹。
  /// [select] 给出时，在文件夹里选中刚导出的那个文件。
  Future<void> _openFolder(String dir, {String? select}) async {
    try {
      if (Platform.isWindows) {
        await Process.run('explorer', select != null && File(select).existsSync() ? ['/select,', select] : [dir]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [dir]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [dir]);
      }
    } catch (_) {}
  }

  /// 品牌 Logo 管理：用户自己导入商标图片，软件不附带。
  Future<void> _manageLogos() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDlg) {
        Widget row(BrandStyle b, bool film) {
          final img = _logos[logoKey(b.key, film: film)];
          return ListTile(
            dense: true,
            leading: SizedBox(
              width: 72,
              height: 28,
              child: img == null
                  ? Center(
                      child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.skewX(-b.skew),
                      child: Text(b.text,
                          style: TextStyle(
                              fontFamily: b.font,
                              fontVariations: [
                                ui.FontVariation('wght', b.weight),
                                if (b.width != 100) ui.FontVariation('wdth', b.width),
                              ],
                              fontStyle: b.italic ? FontStyle.italic : FontStyle.normal,
                              letterSpacing: 13 * b.spacing,
                              fontSize: 13,
                              color: b.color)),
                      ),
                    )
                  : RawImage(image: img, fit: BoxFit.contain),
            ),
            title: Text(b.display),
            subtitle: Text(img == null ? '未导入，使用风格文字' : '已导入 Logo'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(
                onPressed: () async {
                  final res = await FilePicker.platform.pickFiles(type: FileType.image);
                  final path = res?.files.single.path;
                  if (path == null) return;
                  final im = await LogoStore.import(b.key, film, path);
                  setState(() => _logos[logoKey(b.key, film: film)] = im);
                  setDlg(() {});
                },
                child: Text(img == null ? '导入图片' : '更换'),
              ),
              if (img != null)
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () async {
                    await LogoStore.remove(b.key, film);
                    setState(() => _logos.remove(logoKey(b.key, film: film)));
                    setDlg(() {});
                  },
                ),
            ]),
          );
        }

        return AlertDialog(
          title: const Text('品牌 Logo'),
          content: SizedBox(
            width: 480,
            height: 520,
            child: ListView(children: [
              const Text(
                '照片的机身品牌和胶卷品牌会自动识别。没导入图片时用开源字体模拟的品牌风格文字；'
                '导入透明底 PNG 后印框上显示你的图片。\n商标属于各品牌，自己使用没问题，公开发布软件时不要附带商标图片。',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              const Text('相机 / 镜头', style: TextStyle(fontWeight: FontWeight.w600)),
              for (final b in cameraBrands) row(b, false),
              const SizedBox(height: 8),
              const Text('胶卷', style: TextStyle(fontWeight: FontWeight.w600)),
              for (final b in filmBrands) row(b, true),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('完成'))],
        );
      }),
    );
  }

  void _toast(String s) {
    if (!mounted) return;
    // 浮在预览区右下角（右侧设置栏左边）、候选区上方，不挡候选区；3 秒自动消失，也可以点 × 关掉。
    final w = MediaQuery.sizeOf(context).width;
    const boxW = 440.0;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(s, style: const TextStyle(fontSize: 13)),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        showCloseIcon: true,
        margin: EdgeInsets.only(left: w > boxW + 372 ? w - 340 - boxW - 16 : 16, right: w > boxW + 372 ? 356 : 16, bottom: 150),
      ));
  }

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
      label = '正在导入 ${math.min(_importDone + 1, _importTotal)}/$_importTotal  ${(value * 100).round()}%'
          '${_importName.isEmpty ? '' : '  ·  $_importName'}';
    } else {
      return null;
    }
    return PreferredSize(
      preferredSize: const Size.fromHeight(30),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Row(children: [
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
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_mode == EditorMode.collage) _fitSlots(_slotCount);
    final canExport = !_busy &&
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
          if (isDel && _mode == EditorMode.collage && _activeSlot != null && _activeSlot! < _slotPhotos.length &&
              _slotPhotos[_activeSlot!] != null) {
            _removeFromSlot(_activeSlot!);
            return KeyEventResult.handled;
          }
          if (isDel && _picked.isNotEmpty) {
            _deletePicked();
            return KeyEventResult.handled;
          }
          if (ctrl && key == LogicalKeyboardKey.keyA) {
            setState(() => _picked
              ..clear()
              ..addAll(_photos));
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
          title: Row(mainAxisSize: MainAxisSize.min, children: [
            const Text('Frame Studio'),
          ]),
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
        body: Column(children: [
          Expanded(
            child: Row(children: [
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
            ]),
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
        ]),
      ),
      ),
    );
  }

  bool _isEditingText() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText || ctx.findAncestorStateOfType<EditableTextState>() != null;
  }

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
          child: LayoutBuilder(builder: (context, box) {
            final rects = slotRects(box.biggest, spec);
            return DragTarget<PhotoItem>(
              // 从候选区拖照片到画布：拼图放进对应格子，印框则切换当前照片。
              onAcceptWithDetails: (d) {
                final rb = context.findRenderObject() as RenderBox;
                final local = rb.globalToLocal(d.offset);
                setState(() {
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
                      if (i != _hoverSlot) setState(() => _hoverSlot = i < 0 ? null : i);
                    }
                  : null,
              onExit: collage ? (_) => setState(() => _hoverSlot = null) : null,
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
                      setState(() => _activeSlot = i < 0 || i == _activeSlot ? null : i);
                    }
                  : null,
              // 右键 / 长按（iPhone）：从格子里拿掉。
              onSecondaryTapUp: collage
                  ? (d) => _removeFromSlot(rects.indexWhere((r) => r.contains(d.localPosition)))
                  : null,
              onLongPressStart: collage && Platform.isIOS
                  ? (d) => _removeFromSlot(rects.indexWhere((r) => r.contains(d.localPosition)))
                  : null,
              child: Stack(clipBehavior: Clip.none, children: [
                CustomPaint(
                  painter: _Preview(spec, _imageMap),
                  foregroundPainter: collage ? _SlotOverlay(rects, _activeSlot, _dragOut ? _dragSlot : null) : null,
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
              ]),
            ),
            ),
            ),
            );
          }),
        ),
      );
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
    final aspect = _splitGrid.$1 * _cellEff.$1 / (_splitGrid.$2 * _cellEff.$2);
    return AspectRatio(
      aspectRatio: img.width / img.height,
      child: LayoutBuilder(builder: (context, box) {
        final view = box.biggest;
        final crop = cropRectFor(view, aspect, _focusEff, _zoomEff);
        return MouseRegion(
          cursor: SystemMouseCursors.move,
          child: GestureDetector(
            // 拖动移动裁切框
            onPanUpdate: (d) {
              if (_splitOriginal) return;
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
                if (e is PointerScrollEvent && !_splitOriginal) {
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

  Widget _ratioChips() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _chips('比例', [for (final g in aspectGroups) (g, g)], _aspectGroup, (v) => _aspectGroup = v),
        _chips(
          _aspect.platformSize == null ? '' : '平台推荐 ${_aspect.platformSize}（导出仍保持原图像素）',
          [for (final a in aspectPresets.where((a) => a.group == _aspectGroup)) (a, a.label)],
          _aspect,
          (v) => _aspect = v,
        ),
      ]);

  Widget _fitChips() => _chips('照片放进格子的方式', const [
        ((FitMode.crop, FillBackground.solid), '裁切铺满'),
        ((FitMode.fill, FillBackground.solid), '完整 + 纯色'),
        ((FitMode.fill, FillBackground.blur), '完整 + 模糊'),
      ], (_fit, _fit == FitMode.crop ? FillBackground.solid : _bg), (v) {
        _fit = v.$1;
        _bg = v.$2;
      });

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(t, style: Theme.of(context).textTheme.titleSmall),
      );

  /// 印框页：单张照片加框 + 拍摄参数。上面只放边框和比例，文字相关的设置都收在“拍摄参数”里。
  Widget _frameControls() {
    final cur = _current;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _chips('印框样式', const [
          (FrameStyle.exifBar, '参数栏'),
          (FrameStyle.polaroid, '拍立得'),
          (FrameStyle.blurCard, '模糊卡片'),
          (FrameStyle.even, '等宽边'),
          (FrameStyle.none, '无框'),
        ], _frame, (v) {
          _frame = v;
          _captionAlign = null;
        },
            help: '参数栏：底部一条信息栏，左边机身镜头、右边参数日期。\n拍立得：底边加厚，参数居中。\n模糊卡片：原图模糊做背景，照片带圆角阴影。\n无框：也可以印参数（放照片下方或叠在照片上）。'),
        if (_frame != FrameStyle.blurCard &&
            (_frame != FrameStyle.none || (!_aspect.isOriginal && _fit == FitMode.fill)))
          ColorField(
            label: _frame == FrameStyle.none ? '底色' : '边框颜色',
            value: _frameColor,
            onChanged: (v) => setState(() => _frameColor = v ?? _frameColor),
          ),
        if (_frame != FrameStyle.none) ...[
          _label('边框宽度'),
          Slider(value: _frameWidth, min: 0.01, max: 0.12, onChanged: (v) => setState(() => _frameWidth = v)),
          _label(_corner == 0 ? '照片圆角：直角' : '照片圆角'),
          Slider(value: _corner, min: 0, max: 0.04, onChanged: (v) => setState(() => _corner = v < 0.002 ? 0 : v)),
        ],
        _ratioChips(),
        if (!_aspect.isOriginal) ...[
          _fitChips(),
          if (_fit == FitMode.crop)
            Text('在预览上拖动照片可以调整裁切位置，滚轮 / 双指缩放。', style: Theme.of(context).textTheme.bodySmall),
        ],
        Text('预览候选区里当前点中的照片；导出会把所有勾选的照片各自加框（共 ${_selected.length} 张）。',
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
            lines: _lines,
            onLinesChanged: (l) {
              setState(() => _lines = l);
              AppSettings.setCaptionLines(l);
            },
            styleControls: _captionStyleControls(),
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

  /// 文字样式：位置、大小、字体、颜色、品牌 Logo。
  Widget _captionStyleControls() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_frame == FrameStyle.none) ...[
          _chips('参数放在', const [
            (CaptionPlace.below, '照片下方'),
            (CaptionPlace.overlayBottom, '叠在照片上（底部）'),
            (CaptionPlace.overlayTop, '叠在照片上（顶部）'),
          ], _captionPlace, (v) => _captionPlace = v,
              help: '放在照片下方会加一条文字带；叠在照片上不改变照片尺寸，白字带阴影。'),
          if (_captionPlace == CaptionPlace.below && _aspect.isOriginal)
            ColorField(
              label: '文字带底色',
              value: _frameColor,
              onChanged: (v) => setState(() => _frameColor = v ?? _frameColor),
            ),
        ],
        _chips(
          '对齐',
          [
            if (_frame == FrameStyle.exifBar || _frame == FrameStyle.none) (CaptionAlign.split, '左右两侧'),
            (CaptionAlign.left, '靠左'),
            (CaptionAlign.center, '居中'),
            (CaptionAlign.right, '靠右'),
          ],
          _captionAlign ?? (_frame == FrameStyle.exifBar ? CaptionAlign.split : CaptionAlign.center),
          (v) => _captionAlign = v,
        ),
        _label('文字大小'),
        Slider(
          value: _textScale,
          min: 0.5,
          max: 2.5,
          divisions: 20,
          label: '${(_textScale * 100).round()}%',
          onChanged: (v) => setState(() => _textScale = v),
        ),
        _chips('字体（镜头 / 型号 / 参数）', captionFonts, _textFont, (v) => _textFont = v),
        ColorField(
          label: '文字颜色',
          value: _textColor,
          allowAuto: true,
          presets: const [Color(0xFFFFFFFF), Color(0xFF1E1E1E), Color(0xFF8A8A8A), Color(0xFFF08A24), Color(0xFFB8945A)],
          onChanged: (v) => setState(() => _textColor = v),
        ),
        OutlinedButton.icon(
          onPressed: _manageLogos,
          icon: const Icon(Icons.branding_watermark_outlined),
          label: const Text('品牌 Logo（机身 / 胶卷）'),
        ),
      ]);

  Widget _numField(String label, num value, ValueChanged<num> onChanged, {bool integer = false}) => SizedBox(
        width: 72,
        child: TextFormField(
          key: ValueKey('$label-$value'),
          initialValue: integer ? value.toInt().toString() : (value == value.roundToDouble() ? value.toInt().toString() : value.toString()),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
          onFieldSubmitted: (t) {
            final v = num.tryParse(t);
            if (v != null && v > 0 && (!integer || (v >= 1 && v <= 10))) setState(() => onChanged(v));
          },
        ),
      );

  /// 拼图页。
  Widget _collageControls() {
    final count = _slotCount;
    final filled = _slotPhotos.where((p) => p != null).length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<CollageKind>(
          segments: const [
            ButtonSegment(value: CollageKind.template, label: Text('模板')),
            ButtonSegment(value: CollageKind.grid, label: Text('自由网格')),
            ButtonSegment(value: CollageKind.stack, label: Text('纯拼接')),
          ],
          selected: {_kind},
          onSelectionChanged: (v) => setState(() {
            _kind = v.first;
            _activeSlot = null;
            // 自由网格、纯拼接默认不要任何边框和分割线。
            if (_kind != CollageKind.template) {
              _dividers = false;
              _outerBorder = 0;
            }
          }),
        ),
        const SizedBox(height: 16),
        if (_kind == CollageKind.stack) ...[
          Text('每张照片保持自己的比例，不裁切，按顺序排成一列；默认没有边框。', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('上下拼'), icon: Icon(Icons.view_agenda_outlined)),
              ButtonSegment(value: false, label: Text('左右拼'), icon: Icon(Icons.view_column_outlined)),
            ],
            selected: {_stackVertical},
            onSelectionChanged: (v) => setState(() => _stackVertical = v.first),
          ),
          const SizedBox(height: 14),
        ] else if (_free) ...[
          _label('整体比例（宽 : 高）'),
          Row(children: [
            _numField('宽', _freeW, (v) => _freeW = v.toDouble()),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text(':')),
            _numField('高', _freeH, (v) => _freeH = v.toDouble()),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (w, h) in const [(1.0, 1.0), (3.0, 4.0), (4.0, 5.0), (9.0, 16.0), (16.0, 9.0), (3.0, 2.0)])
              ActionChip(
                label: Text('${w.toInt()}:${h.toInt()}'),
                onPressed: () => setState(() {
                  _freeW = w;
                  _freeH = h;
                }),
              ),
          ]),
          const SizedBox(height: 14),
          _label('几行几列'),
          Row(children: [
            _numField('行', _freeRows, (v) => _freeRows = v.toInt(), integer: true),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('×')),
            _numField('列', _freeCols, (v) => _freeCols = v.toInt(), integer: true),
          ]),
          const SizedBox(height: 4),
          Text('输入后按回车生效。默认不留白边，分割线可在下面打开。', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 14),
        ] else ...[
          _label('模板'),
          Wrap(spacing: 6, children: [
            for (final c in templateCategories)
              ChoiceChip(
                label: Text(c),
                selected: c == _templateCategory,
                onSelected: (_) => setState(() => _templateCategory = c),
              ),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final tpl in collageTemplates.where((x) => x.category == _templateCategory))
              _TemplateCard(
                template: tpl,
                selected: identical(tpl, _template),
                onTap: () => setState(() => _template = tpl),
              ),
          ]),
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('推荐组合（模板 + 平台比例）'),
            children: [
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final r in collageRecipes)
                  Tooltip(
                    message: r.note ?? '',
                    child: ActionChip(
                      label: Text(r.label),
                      onPressed: () => setState(() {
                        _template = r.template;
                        _templateCategory = r.template.category;
                        _aspectGroup = r.aspectGroup;
                        _aspect = aspectPresets.firstWhere((a) => a.group == r.aspectGroup && a.label == r.aspectLabel);
                        _fit = FitMode.crop;
                      }),
                    ),
                  ),
              ]),
              const SizedBox(height: 8),
            ],
          ),
          _ratioChips(),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('照片之间的分割线'),
          value: _dividers,
          onChanged: (v) => setState(() => _dividers = v),
        ),
        if (_dividers) ...[
          Slider(value: _gap, min: 0.002, max: 0.06, onChanged: (v) => setState(() => _gap = v)),
        ],
        _label('外边框'),
        Slider(value: _outerBorder, min: 0, max: 0.1, onChanged: (v) => setState(() => _outerBorder = v)),
        if (_dividers || _outerBorder > 0 || (_kind == CollageKind.template && !_aspect.isOriginal))
          ColorField(
            label: '分割线 / 边框颜色',
            value: _dividerColor,
            onChanged: (v) => setState(() => _dividerColor = v ?? _dividerColor),
          ),
        if (_kind != CollageKind.stack) _fitChips(),
        const Divider(height: 24),
        _label('照片顺序'),
        Text(
          '• 在候选区按顺序点照片，依次放进格子 1、2、3…，再点一次取出\n'
          '• 把候选区的照片拖到某个格子上放进去\n'
          '• 在画布上把一个格子拖到另一个格子上松手，两张交换\n'
          '• 在格子里小范围拖动，调整这张照片的裁切位置；鼠标滚轮 / 双指捏合放大缩小（“裁切铺满”时）\n'
          '• 拿掉格子里的照片：点格子右上角 ×、右键（iPhone 长按）、选中格子按 Delete，或把它拖出画布松手',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Text('已放 $filled / $count 格', style: Theme.of(context).textTheme.bodySmall),
        Wrap(spacing: 8, children: [
          TextButton(
            onPressed: () => setState(() {
              _slotPhotos = List<PhotoItem?>.filled(count, null);
              _activeSlot = null;
              _autoFill();
            }),
            child: const Text('按候选区顺序重新填充'),
          ),
          TextButton(
            onPressed: () => setState(() {
              _slotPhotos = List<PhotoItem?>.filled(count, null);
              _activeSlot = null;
            }),
            child: const Text('清空格子'),
          ),
        ]),
      ],
    );
  }

  Widget _splitControls() {
    final img = _current?.image;
    String tileInfo = '';
    if (img != null) {
      final p = _current!;
      final t = _tileSize(p);
      tileInfo = '原图 ${p.origWidth}×${p.origHeight}，每张 ${t.width}×${t.height} 像素（直接取原图像素）'
          '${_useCpuSplit(p) ? '\n超大图：导出时在后台按原文件全分辨率切' : ''}';
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _chips('切成', const [((1, 1), '只裁切 1 张'), ((3, 3), '3×3 九宫格'), ((3, 1), '1 行 3 张'), ((3, 2), '2 行 3 张'), ((2, 2), '2×2')],
            _splitGrid, (v) => _splitGrid = v),
        Row(children: [
          const Text('自定义：'),
          _numField('行', _splitGrid.$2, (v) => _splitGrid = (_splitGrid.$1, v.toInt()), integer: true),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('×')),
          _numField('列', _splitGrid.$1, (v) => _splitGrid = (v.toInt(), _splitGrid.$2), integer: true),
        ]),
        const SizedBox(height: 14),
        Text('每张比例', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('原图比例（不裁切）')),
            ButtonSegment(value: false, label: Text('指定比例')),
          ],
          selected: {_splitOriginal},
          onSelectionChanged: (v) => setState(() => _splitOriginal = v.first),
        ),
        const SizedBox(height: 8),
        if (_splitOriginal)
          Text('整张原图按上面的行列平均切开，不裁掉任何部分，每张的比例跟着原图走（比如 1 行 4 列就是竖着切成 4 条）。',
              style: Theme.of(context).textTheme.bodySmall)
        else ...[
        _chips('', const [
          ((1.0, 1.0), '1:1'),
          ((3.0, 4.0), '3:4'),
          ((4.0, 5.0), '4:5'),
          ((3.0, 2.0), '3:2'),
          ((16.0, 9.0), '16:9'),
          ((9.0, 16.0), '9:16'),
          ((65.0, 24.0), 'XPan 65:24'),
        ], _splitCell,
            (v) => _splitCell = v),
        Row(children: [
          const Text('自定义：'),
          _numField('宽', _splitCell.$1, (v) => _splitCell = (v.toDouble(), _splitCell.$2)),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text(':')),
          _numField('高', _splitCell.$2, (v) => _splitCell = (_splitCell.$1, v.toDouble())),
        ]),
        const SizedBox(height: 4),
        Text('输入后按回车生效，最多 10×10。', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 14),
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
        ],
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
        canvas.drawRect(r.deflate(1.5), Paint()
          ..color = const Color(0xFFE0A050)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
        canvas.drawRect(r, Paint()..color = const Color(0x33E0A050));
      }
      final radius = (r.shortestSide * 0.12).clamp(9.0, 16.0);
      final c = r.topLeft + Offset(radius + 6, radius + 6);
      canvas.drawCircle(c, radius, Paint()..color = const Color(0xCC000000));
      final tp = TextPainter(
        text: TextSpan(text: '${i + 1}', style: TextStyle(color: Colors.white, fontSize: radius * 1.1, fontWeight: FontWeight.w600)),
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
        child: Column(children: [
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
        ]),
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
          Rect.fromLTWH(s.rect.left * size.width, s.rect.top * size.height, s.rect.width * size.width, s.rect.height * size.height),
          const Radius.circular(2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TemplateIcon old) => false;
}
