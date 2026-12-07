part of 'editor_page.dart';

/// 编辑页：导出、切图、文件夹与提示。
extension _ExportPart on _EditorPageState {
  // ---------- 导出 ----------

  Future<String?> _ensureOutDir({bool force = false}) async {
    if (_outDir != null && !force && Directory(_outDir!).existsSync()) return _outDir;
    final dir = await FilePicker.platform.getDirectoryPath(dialogTitle: '选择输出文件夹');
    if (dir == null) return null;
    await AppSettings.setOutputDir(dir);
    _update(() => _outDir = dir);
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
              onPressed: () => _openFolder(File(logPath).parent.path, select: logPath),
              child: const Text('打开日志位置'),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
        ],
      ),
    );
  }

  /// 导出前把用到的照片换成原图（候选区里平时只放工作尺寸的版本，省内存）。
  /// 返回替换后的图片表，以及这次新解码、用完要释放的图片。
  Future<(Map<String, ui.Image>, List<ui.Image>)> _exportImages(Iterable<PhotoItem?> photos) async {
    final map = _imageMap;
    final owned = <ui.Image>[];
    final loaded = <String>{};
    final todo = [
      for (final p in photos)
        if (p != null && p.isFile && p.downscaled && loaded.add(p.path)) p.path,
    ];
    // 同时读 2 张：读图时间约减半，多占的内存（约 50~150 MB）低于后面拼图那一步的峰值。
    try {
      await runPool(todo.length, 2, (i) async {
        final full = await decodeForExport(todo[i]);
        map[todo[i]] = full;
        owned.add(full);
      });
    } catch (_) {
      for (final im in owned) {
        im.dispose();
      }
      rethrow;
    }
    return (map, owned);
  }

  /// 小文件导出时，预览版像素够不够：每张照片都能以不低于 1:1 画进长边 2160 的成品，就不用读原图。
  bool _workEnough(LayoutSpec spec) {
    if (!_social) return false;
    final w = nativeExportWidth(spec, _imageMap);
    return math.max(w.toDouble(), w / spec.aspect) >= kSocialLongSide - 1;
  }

  /// 小文件切图：预览版切出来的每块，不比小文件要的尺寸小。
  bool _splitWorkEnough(PhotoItem p) {
    if (!_social || !p.downscaled) return _social;
    final crop = cropRectFor(
      Size(p.image.width.toDouble(), p.image.height.toDouble()),
      _splitGrid.$1 * _cellEff.$1 / (_splitGrid.$2 * _cellEff.$2),
      _focusEff,
      _zoomEff,
    );
    final workLong = math.max(crop.width / _splitGrid.$1, crop.height / _splitGrid.$2);
    final t = _tileSize(p);
    return workLong >= math.min(kSocialLongSide, math.max(t.width, t.height)) - 1;
  }

  Future<void> _export() async {
    final dir = await _ensureOutDir();
    if (dir == null) return;
    final cancel = CancelToken();
    _update(() {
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
          await splitFileCpu(
            _splitTask(p, outPaths: paths, social: _social),
            cancel: cancel,
            onProgress: (v) {
              final k = v <= 0.3 ? 0 : ((v - 0.3) / 0.7 * n).round();
              _setExport(v, v < 0.3 ? '正在读取原图' : '正在切图 $k/$n');
            },
          );
        } else {
          _setExport(0, _splitWorkEnough(p) ? '正在切图' : '正在读取原图');
          final (imgs, owned) = _splitWorkEnough(p) ? (_imageMap, <ui.Image>[]) : await _exportImages([p]);
          _setExport(0.05, '正在切图');
          final tiles = await splitImage(
            imgs[p.path]!,
            _splitGrid.$1,
            _splitGrid.$2,
            cellW: _cellEff.$1,
            cellH: _cellEff.$2,
            focus: _focusEff,
            zoom: _zoomEff,
          );
          for (var i = 0; i < tiles.length; i++) {
            cancel.check();
            _setExport(0.1 + 0.9 * i / tiles.length, '正在保存 ${i + 1}/${tiles.length}');
            final path = _uniquePath(dir, names[i]);
            await _saveTile(tiles[i], path);
            written.add(path);
          }
          for (final t in tiles) {
            t.dispose();
          }
          for (final o in owned) {
            o.dispose();
          }
        }
        done = _social
            ? '已导出 $n 张（社交媒体小文件，长边不超过 $kSocialLongSide）到 $dir'
            : '已导出 $n 张（每张 ${tile.width}×${tile.height}）到 $dir';
      } else if (_mode == EditorMode.frame) {
        // 印框：每张勾选的照片各自加框导出（批量）。
        // 同时导出 2 张：一张在显卡上渲染时，另一张在后台压缩、写盘（实测快约 30%；3 张会占用过多内存）。
        final list = _selected;
        final prog = List<double>.filled(list.length, 0);
        var finished = 0;
        void report() => _setExport(
          prog.fold<double>(0, (a, b) => a + b) / list.length,
          '正在导出 ${math.min(finished + 1, list.length)}/${list.length}',
        );
        await runPool(list.length, 2, (i) async {
          cancel.check();
          final p = list[i];
          // 先同步占好文件名，避免两张同名照片同时导出时写到同一个文件。
          final path = _uniquePath(dir, '${p.baseName}_frame');
          File(path).createSync();
          placeholders.add(path);
          // 小文件且预览版够用时直接用预览版，否则读原图。
          final spec = _frameSpec(p);
          final (imgs, owned) = _workEnough(spec) ? (_imageMap, <ui.Image>[]) : await _exportImages([p]);
          final ({Uint8List bytes, int width, int height}) out;
          try {
            out = await renderLayoutImage(
              spec,
              imgs,
              social: _social,
              cancel: cancel,
              onProgress: (v) {
                prog[i] = v;
                report();
              },
            );
          } finally {
            for (final o in owned) {
              o.dispose();
            }
          }
          await File(path).writeAsBytes(out.bytes);
          placeholders.remove(path);
          written.add(path);
          finished++;
          report();
        });
        done = '已导出 ${list.length} 张到 $dir';
      } else {
        final spec = _collageSpec();
        final useWork = _workEnough(spec);
        _setExport(0, useWork ? '正在导出拼图' : '正在读取原图');
        final (imgs, owned) = useWork ? (_imageMap, <ui.Image>[]) : await _exportImages(_slotPhotos);
        final ({Uint8List bytes, int width, int height}) out;
        try {
          out = await renderLayoutImage(
            spec,
            imgs,
            social: _social,
            cancel: cancel,
            onProgress: (v) => _setExport(v, v < 0.65 ? '正在渲染拼图' : '正在保存拼图'),
          );
        } finally {
          for (final o in owned) {
            o.dispose();
          }
        }
        final path = _uniquePath(dir, 'collage_${DateTime.now().millisecondsSinceEpoch}');
        await File(path).writeAsBytes(out.bytes);
        written.add(path);
        done = '已导出拼图 ${out.width}×${out.height} 到 $dir';
      }
      if (_openAfterExport) {
        _toast(done);
        await _openFolder(
          dir,
          select: written.isNotEmpty ? written.first : (placeholders.isNotEmpty ? placeholders.first : null),
        );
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
        _update(() {
          _busy = false;
          _cancel = null;
          _exportProgress = null;
        });
      }
    }
  }

  /// 切出来每块的像素尺寸（按原图）。
  ({int width, int height}) _tileSize(PhotoItem p) {
    final crop = cropRectFor(
      Size(p.origWidth.toDouble(), p.origHeight.toDouble()),
      _splitGrid.$1 * _cellEff.$1 / (_splitGrid.$2 * _cellEff.$2),
      _focusEff,
      _zoomEff,
    );
    return (width: (crop.width / _splitGrid.$1).round(), height: (crop.height / _splitGrid.$2).round());
  }

  /// 超大图（预览是缩小版）或切出的块超过显卡上限时，用 CPU 按原文件切。
  bool _useCpuSplit(PhotoItem p) {
    if (!p.isFile || !cpuSplitSupported(p.path)) return false;
    if (isTiff(p.path)) return true; // TIFF 一律按原文件切，保留 16 位
    final t = _tileSize(p);
    return p.beyondGpu || t.width > kMaxGpuSide || t.height > kMaxGpuSide;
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
    _update(() => _busy = true);
    try {
      final List<ui.Image> tiles;
      if (_useCpuSplit(src)) {
        final n = _splitGrid.$1 * _splitGrid.$2;
        _setExport(0, '正在读取原图');
        final pngs = await splitFileCpu(
          _splitTask(src),
          onProgress: (v) {
            final k = v <= 0.3 ? 0 : ((v - 0.3) / 0.7 * n).round();
            _setExport(v, v < 0.3 ? '正在读取原图' : '正在切图 $k/$n');
          },
        );
        tiles = [];
        for (final b in pngs) {
          final sz = await encodedSize(b);
          final big = needsPreviewDownscale(sz.width, sz.height);
          tiles.add(
            (await (await ui.instantiateImageCodec(
              b,
              targetWidth: big && sz.width >= sz.height ? kPreviewSide : null,
              targetHeight: big && sz.height > sz.width ? kPreviewSide : null,
            )).getNextFrame()).image,
          );
        }
      } else {
        final (imgs, owned) = await _exportImages([src]);
        tiles = await splitImage(
          imgs[src.path]!,
          _splitGrid.$1,
          _splitGrid.$2,
          cellW: _cellEff.$1,
          cellH: _cellEff.$2,
          focus: _focusEff,
          zoom: _zoomEff,
        );
        for (final o in owned) {
          o.dispose();
        }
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
        _update(() {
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
    Canvas(rec).drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(0, 0, w, h),
      Paint()..filterQuality = FilterQuality.medium,
    );
    return rec.endRecording().toImage(w.toInt(), h.round().clamp(1, 100000));
  }

  /// 用系统文件管理器打开文件夹。
  /// [select] 给出时，在文件夹里选中刚导出的那个文件。
  Future<void> _openFolder(String dir, {String? select}) async {
    try {
      if (Platform.isWindows) {
        await Process.run('explorer', select != null && File(select).existsSync() ? ['/select,', select] : [dir]);
      } else if (Platform.isMacOS) {
        await Process.run('open', select != null && File(select).existsSync() ? ['-R', select] : [dir]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [dir]);
      }
    } catch (_) {}
  }

  /// 品牌 Logo 管理：用户自己导入商标图片，软件不附带。
  Future<void> _manageLogos() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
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
                          child: Text(
                            b.text,
                            style: TextStyle(
                              fontFamily: b.font,
                              fontVariations: [
                                ui.FontVariation('wght', b.weight),
                                if (b.width != 100) ui.FontVariation('wdth', b.width),
                              ],
                              fontStyle: b.italic ? FontStyle.italic : FontStyle.normal,
                              letterSpacing: 13 * b.spacing,
                              fontSize: 13,
                              color: b.color,
                            ),
                          ),
                        ),
                      )
                    : RawImage(image: img, fit: BoxFit.contain),
              ),
              title: Text(b.display),
              subtitle: Text(img == null ? '未导入，使用风格文字' : '已导入 Logo'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () async {
                      final res = await FilePicker.platform.pickFiles(type: FileType.image);
                      final path = res?.files.single.path;
                      if (path == null) return;
                      final im = await LogoStore.import(b.key, film, path);
                      _update(() => _logos[logoKey(b.key, film: film)] = im);
                      setDlg(() {});
                    },
                    child: Text(img == null ? '导入图片' : '更换'),
                  ),
                  if (img != null)
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      onPressed: () async {
                        await LogoStore.remove(b.key, film);
                        _update(() => _logos.remove(logoKey(b.key, film: film)));
                        setDlg(() {});
                      },
                    ),
                ],
              ),
            );
          }

          return AlertDialog(
            title: const Text('品牌 Logo'),
            content: SizedBox(
              width: 480,
              height: 520,
              child: ListView(
                children: [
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
                ],
              ),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('完成'))],
          );
        },
      ),
    );
  }

  void _toast(String s) {
    if (!mounted) return;
    // 浮在预览区右下角（右侧设置栏左边）、候选区上方，不挡候选区；3 秒自动消失，也可以点 × 关掉。
    final w = MediaQuery.sizeOf(context).width;
    const boxW = 440.0;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(s, style: const TextStyle(fontSize: 13)),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
          showCloseIcon: true,
          margin: EdgeInsets.only(
            left: w > boxW + 372 ? w - 340 - boxW - 16 : 16,
            right: w > boxW + 372 ? 356 : 16,
            bottom: 150,
          ),
        ),
      );
  }
}
