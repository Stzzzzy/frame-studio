part of 'editor_page.dart';

/// 编辑页：导入照片、候选区多选。
extension _ImportPart on _EditorPageState {
  // ---------- 导入 / 候选区 ----------

  void _setExport(double v, String label) {
    if (!mounted) return;
    _update(() {
      _exportProgress = v.clamp(0.0, 1.0);
      _exportLabel = label;
    });
  }

  Future<void> _addFiles(Iterable<String> paths) async {
    final todo = paths
        .where((p) => _imageExts.contains(p.split('.').last.toLowerCase()) && !_photos.any((x) => x.path == p))
        .toList();
    if (todo.isEmpty) return;
    _update(() => _importTotal += todo.length);
    // 先让出一帧，让文件选择框立刻关闭、界面显示“正在导入”，再开始解码。
    await Future<void>.delayed(const Duration(milliseconds: 50));
    for (final path in todo) {
      if (mounted) _update(() => _importName = path.split(RegExp(r'[\\/]')).last);
      try {
        final tiff = isTiff(path);
        // TIFF 可能有 1 GB：不在界面线程整份读进内存，解码和 EXIF 都在后台按需读文件。
        final bytes = tiff ? Uint8List(0) : await File(path).readAsBytes();
        // 读 EXIF 在后台线程进行，和下面的解码同时跑，不用先等它。
        // 用顶层函数，避免把界面对象带进后台线程（之前因此导致所有照片打开失败）。
        // JPEG 的 EXIF 在文件开头，只交前 1 MB；TIFF 的参数可能在任意位置，后台直接按位置读文件。
        final exifFuture =
            (tiff
                    ? compute(_readExifFile, path)
                    : compute(
                        _readExif,
                        Uint8List.fromList(bytes.length > 1 << 20 ? Uint8List.sublistView(bytes, 0, 1 << 20) : bytes),
                      ))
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
          )).getNextFrame()).image;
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
          _toast(
            '${item.name} 是 ${item.origWidth}×${item.origHeight} 的超大图：预览用缩小版；切图会按原图全分辨率导出，印框/拼图用缩小版（长边 $kPreviewSide）。',
          );
        }
        // 没有 EXIF 的（胶片扫描件）默认沿用上一张手动填写的机身/镜头/胶卷。
        if (exif == null && _current != null && !_current!.hasExif) {
          final c = _current!.info;
          item.info = ShotInfo(camera: c.camera, lens: c.lens, film: c.film, iso: c.iso);
        }
        if (!mounted) return;
        _update(() {
          _photos.add(item);
          _current ??= item;
          _importDone++;
        });
      } catch (e, st) {
        if (mounted) _update(() => _importDone++);
        final log = await AppLog.error('导入失败：$path', e, st);
        _toast('无法打开 ${path.split(RegExp(r'[\\/]')).last}：$e${log == null ? '' : '（详情见日志 $log）'}');
      }
    }
    if (mounted && _importDone >= _importTotal) {
      _update(() {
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
    _update(() {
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

  void _remove(PhotoItem p) => _update(() {
    _picked.remove(p);
    _photos.remove(p);
    if (identical(_current, p)) _current = _photos.isEmpty ? null : _photos.first;
  });
}
